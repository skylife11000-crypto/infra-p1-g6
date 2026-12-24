<?php
declare(strict_types=1);

function connectDb(array $config, string $host): PDO
{
    return new PDO(
        "mysql:host=$host;dbname=portal;charset=utf8mb4",
        $config['user'],
        $config['password'],
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_TIMEOUT => 2]
    );
}

function escape(string $value): string
{
    return htmlspecialchars($value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function makeReceiptToken(string $secret, int $ts): string
{
    return $ts . '.' . hash_hmac('sha256', 'portal-receipt|' . $ts, $secret);
}

function verifyReceiptToken(?string $token, string $secret, int $ttl = 60): bool
{
    if (!is_string($token) || !preg_match('/^(\d{10})\.([0-9a-f]{64})$/', $token, $m)) {
        return false;
    }
    $ts = (int) $m[1];
    $now = time();
    if ($ts > $now + 5 || ($now - $ts) > $ttl) {
        return false;
    }
    return hash_equals(makeReceiptToken($secret, $ts), $token);
}

$node = gethostname() ?: 'unknown';
header("X-Portal-Node: $node");
$config = parse_ini_file('/etc/portal/database.ini');
$receiptSecret = hash('sha256', 'portal-receipt-kdf-v1|' . (string) ($config['receipt_secret'] ?? $config['password'] ?? ''));
$feedbackCategories = [
    '' => '',
    'network' => '网络故障',
    'lab' => '教学实训',
    'campus' => '校园生活',
    'other' => '其他建议',
];
$sent = ($_GET['sent'] ?? null) === '1'
    && verifyReceiptToken($_COOKIE['portal_receipt'] ?? null, $receiptSecret);
if ($sent) {
    setcookie('portal_receipt', '', [
        'expires' => time() - 3600,
        'path' => '/',
        'secure' => true,
        'httponly' => true,
        'samesite' => 'Lax',
    ]);
}
$rawPage = $_GET['page'] ?? 'home';
$page = is_string($rawPage) && in_array($rawPage, ['home', 'notices', 'feedback', 'help'], true) ? $rawPage : 'home';
$rawCat = $_GET['cat'] ?? '';
$initCat = is_string($rawCat) ? trim($rawCat) : '';

try {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        if (parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH) !== '/feedback') {
            header('Allow: GET, HEAD');
            http_response_code(405);
            exit('请从意见反馈表单提交。');
        }
        $rawMessage = $_POST['message'] ?? null;
        $rawCategory = $_POST['category'] ?? '';
        if (!is_string($rawMessage) || !is_string($rawCategory) || !array_key_exists($rawCategory, $feedbackCategories)) {
            http_response_code(400);
            exit('请求参数格式无效，请重新填写反馈。');
        }
        $message = trim($rawMessage);
        $prefix = $feedbackCategories[$rawCategory] !== '' ? '[' . $feedbackCategories[$rawCategory] . '] ' : '';
        $storedMessage = $prefix . $message;
        if ($message === '' || strlen($storedMessage) > 600) {
            http_response_code(400);
            exit('请输入 1 至 600 字节的留言（含分类前缀）。');
        }
        $db = connectDb($config, $config['primary']);
        $stmt = $db->prepare('INSERT INTO feedback(message) VALUES (?)');
        $stmt->execute([$storedMessage]);
        setcookie('portal_receipt', makeReceiptToken($receiptSecret, time()), [
            'expires' => time() + 60,
            'path' => '/',
            'secure' => true,
            'httponly' => true,
            'samesite' => 'Lax',
        ]);
        header('Location: /?sent=1', true, 303);
        exit;
    }
    $readHost = $sent ? $config['primary'] : $config['replica'];
    try {
        $db = connectDb($config, $readHost);
        $notices = $db->query('SELECT id, title, body FROM notices ORDER BY id DESC LIMIT 12')->fetchAll(PDO::FETCH_ASSOC);
    } catch (PDOException $e) {
        if ($readHost === $config['primary']) {
            throw $e;
        }
        $readHost = $config['primary'];
        $db = connectDb($config, $readHost);
        $notices = $db->query('SELECT id, title, body FROM notices ORDER BY id DESC LIMIT 12')->fetchAll(PDO::FETCH_ASSOC);
        error_log("portal read fallback to primary: $node");
    }
    header('X-Portal-DB: ' . ($readHost === $config['primary'] ? 'primary' : 'replica'));
} catch (Throwable $e) {
    error_log('portal database request failed');
    http_response_code(503);
    require __DIR__ . '/portal-errors/503.html';
    exit;
}

$noticeMeta = [
    1 => ['category' => '校园生活', 'pinned' => false],
    2 => ['category' => '教学实训', 'pinned' => false],
    3 => ['category' => '网络服务', 'pinned' => false],
    4 => ['category' => '教学实训', 'pinned' => true],
    5 => ['category' => '网络服务', 'pinned' => false],
    6 => ['category' => '校园生活', 'pinned' => false],
];
$titleFallback = [
    '校园网络维护' => '网络服务',
    '课程设计实训' => '教学实训',
    '图书馆开放安排' => '校园生活',
];

$enrichedNotices = [];
foreach ($notices as $notice) {
    $id = (int) ($notice['id'] ?? 0);
    $meta = $noticeMeta[$id] ?? ['category' => ($titleFallback[$notice['title']] ?? '其他公告'), 'pinned' => false];
    $enrichedNotices[] = [
        'id' => $id,
        'title' => (string) $notice['title'],
        'body' => (string) $notice['body'],
        'category' => $meta['category'],
        'pinned' => (bool) $meta['pinned'],
    ];
}
usort($enrichedNotices, static function (array $a, array $b): int {
    if ($a['pinned'] !== $b['pinned']) {
        return $b['pinned'] <=> $a['pinned'];
    }
    return $b['id'] <=> $a['id'];
});

$availableCategories = array_values(array_unique(array_column($enrichedNotices, 'category')));
$activeNoticeCat = ($page === 'notices' && in_array($initCat, $availableCategories, true)) ? $initCat : '';
$selectedFbCat = ($page === 'feedback' && $initCat !== '' && array_key_exists($initCat, $feedbackCategories)) ? $initCat : 'network';

if ($sent) {
    $readStatus = '提交回执 · 主库读取';
} elseif ($config['primary'] === $config['replica']) {
    $readStatus = '主库读取（单实例）';
} elseif ($readHost === $config['replica']) {
    $readStatus = '从库读取';
} else {
    $readStatus = '从库异常 · 回退主库';
}
$responseTime = new DateTimeImmutable('now', new DateTimeZone('Asia/Shanghai'));
$shortNode = explode('.', $node)[0] ?: $node;
$pageTitles = [
    'home' => '校园门户',
    'notices' => '通知公告 · 校园门户',
    'feedback' => '意见反馈 · 校园门户',
    'help' => '帮助与状态 · 校园门户',
];
?><!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title><?=escape($pageTitles[$page])?></title>
  <script>try{if(localStorage.getItem('portal-theme')==='dark')document.documentElement.dataset.theme='dark';}catch{}</script>
  <link rel="stylesheet" href="/assets/ui/style.css?v=20261224">
  <script src="/assets/ui/portal.js?v=20261224" defer></script>
</head>
<body>
  <a class="skip" href="#main-content">跳至正文</a>
  <header class="top"><div class="shell top-inner">
    <a class="brand" href="/"><span class="mark" aria-hidden="true">校</span><span>校园门户</span></a>
    <nav class="nav-links" aria-label="主导航">
      <a href="/" class="<?=$page === 'home' ? 'is-current' : ''?>" <?=$page === 'home' ? 'aria-current="page"' : ''?>>首页</a>
      <a href="/?page=notices" class="<?=$page === 'notices' ? 'is-current' : ''?>" <?=$page === 'notices' ? 'aria-current="page"' : ''?>>通知公告</a>
      <a href="/?page=feedback" class="<?=$page === 'feedback' ? 'is-current' : ''?>" <?=$page === 'feedback' ? 'aria-current="page"' : ''?>>意见反馈</a>
      <a href="/?page=help" class="<?=$page === 'help' ? 'is-current' : ''?>" <?=$page === 'help' ? 'aria-current="page"' : ''?>>帮助与状态</a>
      <a href="/monitor/" class="nav-monitor"><span class="nav-live-dot" aria-hidden="true"></span>运行监控</a>
    </nav>
    <button type="button" id="portal-theme" class="theme" hidden>深色模式</button>
  </div></header>

  <main class="shell main-wrap" id="main-content">
    <?php if ($sent): ?>
      <div class="receipt-banner" role="status" tabindex="-1">
        <div><strong>留言已提交，感谢你的反馈。</strong><span>当前页面已通过主库读取回执（<?=escape($shortNode)?>）。</span></div>
        <a href="/?page=feedback" class="link-pill">继续提交</a>
      </div>
    <?php endif; ?>

    <?php if ($page === 'home'): ?>
      <section class="hero-split" aria-labelledby="welcome">
        <div class="hero-left">
          <span class="hero-eyebrow">CAMPUS PORTAL · HTTPS 加密服务</span>
          <h1 id="welcome">校园信息门户</h1>
          <p class="hero-desc">集中发布校园与实训通知，提供快捷服务入口与意见反馈通道。分页浏览更清爽，检索与报障一步直达。</p>
          <div class="hero-actions">
            <a class="btn-hero-primary" href="/?page=notices">浏览全部公告（<?=count($enrichedNotices)?>）</a>
            <a class="btn-hero-ghost" href="/?page=feedback">提交意见反馈</a>
          </div>
        </div>
        <aside class="hero-status" aria-label="实时运行状态">
          <div class="status-head"><span class="status-dot" aria-hidden="true"></span><span>集群实时状态</span></div>
          <dl class="status-list">
            <div><dt>北京时间</dt><dd><time id="live-clock" datetime="<?=$responseTime->format(DateTimeInterface::ATOM)?>" data-epoch="<?=$responseTime->getTimestamp()?>"><?=$responseTime->format('H:i:s')?></time></dd></div>
            <div><dt>响应节点</dt><dd><?=escape($shortNode)?></dd></div>
            <div><dt>数据路由</dt><dd><?=escape($readStatus)?></dd></div>
            <div><dt>当前公告</dt><dd><?=count($enrichedNotices)?> 条</dd></div>
          </dl>
          <a class="status-more" href="/?page=help">节点详情与 6 次轮询探测 →</a>
        </aside>
      </section>

      <div class="home-grid">
        <section class="panel" aria-labelledby="featured-heading">
          <div class="panel-heading">
            <h2 id="featured-heading">精选通知公告</h2>
            <a class="more-link" href="/?page=notices">查看全部 <?=count($enrichedNotices)?> 条 →</a>
          </div>
          <div class="notice-list">
            <?php foreach (array_slice($enrichedNotices, 0, 3) as $index => $notice): ?>
              <details class="notice" <?=$index === 0 ? 'open' : ''?>>
                <summary>
                  <?php if ($notice['pinned']): ?><span class="tag tag-pin">置顶</span><?php endif; ?>
                  <span class="tag"><?=escape($notice['category'])?></span>
                  <span class="notice-title"><?=escape($notice['title'])?></span>
                </summary>
                <p><?=escape($notice['body'])?></p>
              </details>
            <?php endforeach; ?>
          </div>
        </section>

        <section class="panel" aria-labelledby="services-heading">
          <div class="panel-heading">
            <h2 id="services-heading">快捷服务入口</h2>
            <span class="muted-note">站内与内网直达</span>
          </div>
          <div class="svc-grid-2x2">
            <a class="svc-tile" href="/?page=feedback&amp;cat=network">
              <span class="svc-badge">高频</span>
              <strong>校园网报障</strong>
              <p>直达反馈页并预选网络故障</p>
            </a>
            <a class="svc-tile" href="/?page=notices&amp;cat=%E6%95%99%E5%AD%A6%E5%AE%9E%E8%AE%AD">
              <span class="svc-badge">筛选</span>
              <strong>教学实训通知</strong>
              <p>查看课程实训与答辩安排</p>
            </a>
            <a class="svc-tile svc-tile-monitor" href="/monitor/">
              <span class="svc-badge svc-badge-live">实时仪表盘</span>
              <strong>集群运行监控</strong>
              <p>四层拓扑、分流环图与故障事件流</p>
            </a>
            <a class="svc-tile" href="https://dual.portal.edu.cn/" target="_blank" rel="noopener">
              <span class="svc-badge svc-badge-alt">双 VIP</span>
              <strong>双活入口验证</strong>
              <p>访问 dual.portal.edu.cn</p>
            </a>
          </div>
        </section>
      </div>

    <?php elseif ($page === 'notices'): ?>
      <section class="page-head">
        <div>
          <span class="eyebrow">NOTICES</span>
          <h1>通知公告</h1>
          <p class="muted-note">按类别筛选或输入关键词，点击标题展开阅读完整内容。</p>
        </div>
        <span class="count-chip" id="notice-count"><?=count($enrichedNotices)?> 条公告</span>
      </section>

      <section class="panel" id="notices" aria-label="公告列表">
        <div id="notice-tools" class="notice-tools" data-init-cat="<?=escape($activeNoticeCat)?>" hidden>
          <div class="pill-bar" role="group" aria-label="公告分类筛选">
            <button type="button" class="pill <?=$activeNoticeCat === '' ? 'is-active' : ''?>" data-filter="" aria-pressed="<?=$activeNoticeCat === '' ? 'true' : 'false'?>">全部</button>
            <?php foreach ($availableCategories as $cat): ?>
              <button type="button" class="pill <?=$activeNoticeCat === $cat ? 'is-active' : ''?>" data-filter="<?=escape($cat)?>" aria-pressed="<?=$activeNoticeCat === $cat ? 'true' : 'false'?>"><?=escape($cat)?></button>
            <?php endforeach; ?>
          </div>
          <label class="search-box">
            <span class="sr-only">搜索公告</span>
            <input id="notice-search" type="search" placeholder="输入标题或正文关键词…">
          </label>
        </div>
        <?php if (!$enrichedNotices): ?><p class="empty">当前暂无公告。</p><?php endif; ?>
        <p id="notice-empty" class="empty" role="status" hidden>没有匹配的公告，请换个关键词或切换分类。</p>
        <div id="notice-list" class="notice-list">
          <?php foreach ($enrichedNotices as $index => $notice): ?>
            <details class="notice" data-category="<?=escape($notice['category'])?>" <?=$index < 2 ? 'open' : ''?>>
              <summary>
                <?php if ($notice['pinned']): ?><span class="tag tag-pin">置顶</span><?php endif; ?>
                <span class="tag"><?=escape($notice['category'])?></span>
                <span class="notice-title"><?=escape($notice['title'])?></span>
              </summary>
              <p><?=escape($notice['body'])?></p>
            </details>
          <?php endforeach; ?>
        </div>
      </section>

    <?php elseif ($page === 'feedback'): ?>
      <section class="page-head">
        <div>
          <span class="eyebrow">FEEDBACK</span>
          <h1>意见反馈</h1>
          <p class="muted-note">提交校园服务建议或网络故障排查信息，系统将通过主库安全写入。</p>
        </div>
      </section>

      <div class="feedback-grid">
        <section class="panel" id="feedback" aria-labelledby="fb-form-heading">
          <h2 id="fb-form-heading">填写反馈单</h2>
          <form method="post" action="/feedback" class="fb-form">
            <fieldset class="cat-group">
              <legend>反馈类型</legend>
              <div class="cat-options">
                <?php foreach (['network' => '网络故障', 'lab' => '教学实训', 'campus' => '校园生活', 'other' => '其他建议'] as $val => $label): ?>
                  <label class="cat-pill"><input type="radio" name="category" value="<?=$val?>" <?=$selectedFbCat === $val ? 'checked' : ''?>><span><?=$label?></span></label>
                <?php endforeach; ?>
              </div>
            </fieldset>
            <label for="message">留言内容</label>
            <textarea id="message" name="message" required maxlength="600" rows="6" aria-describedby="message-limit message-error" placeholder="请描述问题发生时间、访问地址、操作步骤或改进建议…"></textarea>
            <div class="form-help"><small id="message-limit">含分类前缀最多 600 字节（约 190 个汉字）</small><small id="message-count" hidden></small></div>
            <p id="message-error" class="error" role="status" hidden>留言超过 600 字节（含分类前缀），请缩短后再提交。</p>
            <button type="submit" class="btn-primary">提交反馈</button>
          </form>
        </section>

        <aside class="panel guide-card" aria-labelledby="guide-heading">
          <h2 id="guide-heading">填报说明与隐私提示</h2>
          <ul class="guide-list">
            <li><strong>故障排查要素</strong>：如遇访问异常，建议注明发生时间、访问域名（主入口或双活入口）及提示状态码。</li>
            <li><strong>隐私保护</strong>：留言采用最小权限私密入库，不对外公开展示；请勿填写密码、学号或个人手机号。</li>
            <li><strong>提交回执机制</strong>：提交成功后将返回 <code>303</code> 并跳转至回执页，自动切换主库读取以确保状态立即可见。</li>
            <li><strong>频率限制</strong>：为防止异常刷屏，入口负载均衡已开启每秒限流保护，请勿短时间内重复提交。</li>
          </ul>
        </aside>
      </div>

    <?php else: ?>
      <section class="page-head">
        <div>
          <span class="eyebrow">HELP &amp; STATUS</span>
          <h1>帮助与运行状态</h1>
          <p class="muted-note">常见问题解答、本次请求链路详情与节点轮询演示探测工具。</p>
        </div>
      </section>

      <div class="status-two-col">
        <section class="panel" aria-labelledby="visit-heading">
          <h2 id="visit-heading">本次访问详情</h2>
          <dl class="detail-dl">
            <dt>后端服务节点</dt><dd><code><?=escape($node)?></code></dd>
            <dt>数据读取路径</dt><dd><?=escape($readStatus)?></dd>
            <dt>服务器时间</dt><dd><time id="live-clock" datetime="<?=$responseTime->format(DateTimeInterface::ATOM)?>" data-epoch="<?=$responseTime->getTimestamp()?>"><?=$responseTime->format('Y-m-d H:i:s')?></time>（北京时间）</dd>
            <dt>运行监控入口</dt><dd><a href="/monitor/">同域运行监控（/monitor/）</a> · <a href="http://192.168.100.11:9090/consoles/portal.html" target="_blank" rel="noopener">带外直连 :9090</a></dd>
          </dl>
        </section>

        <section class="panel" id="probe-panel" aria-labelledby="probe-heading">
          <div class="panel-heading">
            <h2 id="probe-heading">节点轮询实时探测</h2>
            <button type="button" id="run-probe" class="btn-primary btn-sm" hidden>连续探测 6 次</button>
          </div>
          <p id="probe-status" class="muted-note" style="margin-top:8px">点击按钮顺序发送 6 次同源探测（禁用缓存），直观观测双 Web 轮询与读路由；正式 P6 验收仍以 20 次脚本为准。</p>
          <div class="probe-table-wrap" id="probe-table-wrap" hidden>
            <table class="probe-table">
              <thead><tr><th>#</th><th>HTTP</th><th>边缘入口</th><th>后端节点</th><th>读路由</th><th>耗时</th></tr></thead>
              <tbody id="probe-body"></tbody>
            </table>
          </div>
        </section>
      </div>

      <section class="faq-section" aria-labelledby="faq-heading">
        <h2 id="faq-heading" class="sub-heading">常见问题（FAQ）</h2>
        <div class="faq-grid">
          <details class="faq-card" open>
            <summary>门户主域名与双活域名有什么区别？</summary>
            <p><code>www.portal.edu.cn</code> 固定解析至主入口 VIP（.100），主节点故障时自动漂移至备用节点；<code>dual.portal.edu.cn</code> 同时解析至 .100 与 .101，用于演示双活负载分担。</p>
          </details>
          <details class="faq-card" open>
            <summary>浏览器打开提示证书不受信任怎么办？</summary>
            <p>本门户使用实训内网自建 CA 签发的 TLS 证书。请在实验宿主机按部署手册导入 <code>lab-ca.crt</code> 至受信任的根证书颁发机构后刷新。</p>
          </details>
          <details class="faq-card">
            <summary>提交反馈后为什么显示「主库读取」？</summary>
            <p>常规浏览公告走 MySQL 从库分担读压力；提交反馈写入主库后，跳转回执页（<code>/?sent=1</code>）主动走主库读取，避免主从复制极短窗口内的读取延迟。</p>
          </details>
          <details class="faq-card">
            <summary>为什么外部网络打不开监控看板？</summary>
            <p>出于最小暴露原则，Prometheus 9090 端口防火墙仅放行宿主机（<code>192.168.100.1</code>），请在授权宿主机浏览器中直接访问并绕过代理。</p>
          </details>
        </div>
      </section>
    <?php endif; ?>
  </main>

  <footer class="site-footer">
    <div class="shell footer-inner">
      <span>校园门户 · 实训高可用集群演示</span>
      <span>节点：<?=escape($shortNode)?> · 路由：<?=escape($readStatus)?></span>
    </div>
  </footer>
</body>
</html>
