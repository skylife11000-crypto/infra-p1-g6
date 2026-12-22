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

$node = gethostname() ?: 'unknown';
header("X-Portal-Node: $node");
$config = parse_ini_file('/etc/portal/database.ini');
$feedbackCategories = [
    '' => '',
    'network' => '网络故障',
    'lab' => '教学实训',
    'campus' => '校园生活',
    'other' => '其他建议',
];
$sent = ($_GET['sent'] ?? null) === '1';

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
?><!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>校园门户</title>
  <script>try{if(localStorage.getItem('portal-theme')==='dark')document.documentElement.dataset.theme='dark';}catch{}</script>
  <link rel="stylesheet" href="/assets/ui/style.css">
  <script src="/assets/ui/portal.js" defer></script>
</head>
<body>
  <a class="skip" href="#notices">跳至公告</a>
  <header class="top"><div class="shell top-inner">
    <a class="brand" href="/"><span class="mark" aria-hidden="true">校</span><span>校园门户</span></a>
    <nav aria-label="页面导航">
      <a href="#services">服务入口</a>
      <a href="#notices">通知公告</a>
      <a href="#feedback">意见反馈</a>
      <a href="#faq">常见问题</a>
      <button type="button" id="portal-theme" class="theme" hidden>深色模式</button>
    </nav>
  </div></header>

  <main class="shell">
    <section class="hero" aria-labelledby="welcome">
      <div class="hero-copy">
        <span class="hero-eyebrow">CAMPUS PORTAL · HTTPS 加密服务</span>
        <h1 id="welcome">校园信息门户</h1>
        <p>集中发布校园与实训通知，提供快捷服务入口与意见反馈通道。</p>
      </div>
      <div class="stat-strip" aria-label="站点运行概览">
        <div class="stat-item">
          <span class="stat-label">当前通知公告</span>
          <strong class="stat-val"><?=count($enrichedNotices)?> 条</strong>
        </div>
        <div class="stat-item">
          <span class="stat-label">北京时间</span>
          <strong class="stat-val"><time id="live-clock" datetime="<?=$responseTime->format(DateTimeInterface::ATOM)?>" data-epoch="<?=$responseTime->getTimestamp()?>"><?=$responseTime->format('H:i:s')?></time></strong>
        </div>
        <div class="stat-item">
          <span class="stat-label">本次响应节点</span>
          <strong class="stat-val"><?=escape($shortNode)?></strong>
        </div>
        <div class="stat-item">
          <span class="stat-label">数据读取路径</span>
          <strong class="stat-val"><?=escape($readStatus)?></strong>
        </div>
      </div>
    </section>

    <section class="services" id="services" aria-labelledby="services-heading">
      <div class="section-head">
        <h2 id="services-heading">快捷服务入口</h2>
        <span class="muted-note">全部为站内及实训内网真实可用入口</span>
      </div>
      <div class="service-grid">
        <a class="service-card" href="#feedback" data-quick-report="network">
          <span class="svc-badge">高频服务</span>
          <strong>校园网快速报障</strong>
          <p>直达反馈表单并自动选中「网络故障」分类。</p>
        </a>
        <a class="service-card" href="#notices" data-quick-category="教学实训">
          <span class="svc-badge">直达筛选</span>
          <strong>教学实训通知</strong>
          <p>一键筛选课程设计实训与答辩验收相关公告。</p>
        </a>
        <a class="service-card" href="http://192.168.100.11:9090/consoles/portal.html" target="_blank" rel="noopener">
          <span class="svc-badge svc-badge-alt">仅内网 .1 可达</span>
          <strong>七节点监控看板</strong>
          <p>查看 Prometheus 采集的集群节点与 HTTPS 探测。</p>
        </a>
        <a class="service-card" href="https://dual.portal.edu.cn/" target="_blank" rel="noopener">
          <span class="svc-badge svc-badge-alt">双 VIP 入口</span>
          <strong>双活域名访问</strong>
          <p>经 dual.portal.edu.cn 验证双入口高可用承接。</p>
        </a>
      </div>
    </section>

    <div class="layout">
      <section class="panel" id="notices" aria-labelledby="notices-heading">
        <div class="panel-heading">
          <h2 id="notices-heading">通知公告</h2>
          <span id="notice-count"><?=count($enrichedNotices)?> 条</span>
        </div>
        <div id="notice-tools" class="notice-tools" hidden>
          <div class="pill-bar" role="group" aria-label="公告分类筛选">
            <button type="button" class="pill is-active" data-filter="" aria-pressed="true">全部</button>
            <?php foreach ($availableCategories as $cat): ?>
              <button type="button" class="pill" data-filter="<?=escape($cat)?>" aria-pressed="false"><?=escape($cat)?></button>
            <?php endforeach; ?>
          </div>
          <label class="search-box">
            <span class="sr-only">搜索公告</span>
            <input id="notice-search" type="search" placeholder="搜索标题或正文关键词…">
          </label>
        </div>
        <?php if (!$enrichedNotices): ?><p class="empty">当前暂无公告。</p><?php endif; ?>
        <p id="notice-empty" class="empty" role="status" hidden>没有匹配的公告，请换个关键词或切换分类。</p>
        <div id="notice-list">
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

      <section class="panel feedback" id="feedback" aria-labelledby="feedback-heading">
        <h2 id="feedback-heading">意见反馈</h2>
        <?php if ($sent): ?><p class="success" role="status" tabindex="-1">留言已提交，感谢你的反馈。</p><?php endif; ?>
        <p class="intro">报障时请写明发生时间、操作步骤和页面提示。请勿填写密码或个人敏感信息。</p>
        <form method="post" action="/feedback">
          <fieldset class="cat-group">
            <legend>反馈类型</legend>
            <div class="cat-options">
              <label class="cat-pill"><input type="radio" name="category" value="network" checked><span>网络故障</span></label>
              <label class="cat-pill"><input type="radio" name="category" value="lab"><span>教学实训</span></label>
              <label class="cat-pill"><input type="radio" name="category" value="campus"><span>校园生活</span></label>
              <label class="cat-pill"><input type="radio" name="category" value="other"><span>其他建议</span></label>
            </div>
          </fieldset>
          <label for="message">留言内容</label>
          <textarea id="message" name="message" required maxlength="600" rows="5" aria-describedby="message-limit message-error" placeholder="请描述你遇到的问题或建议"></textarea>
          <div class="form-help"><small id="message-limit">含分类前缀最多 600 字节（约 190 个汉字）</small><small id="message-count" hidden></small></div>
          <p id="message-error" class="error" role="status" hidden>留言超过 600 字节（含分类前缀），请缩短后再提交。</p>
          <button type="submit" class="btn-primary">提交反馈</button>
        </form>
      </section>
    </div>

    <section class="faq-section" id="faq" aria-labelledby="faq-heading">
      <div class="section-head">
        <h2 id="faq-heading">常见问题与使用说明</h2>
        <span class="muted-note">内网访问、证书信任与实训操作速查</span>
      </div>
      <div class="faq-grid">
        <details class="faq-card">
          <summary>门户主域名与双活域名有什么区别？</summary>
          <p><code>www.portal.edu.cn</code> 固定解析至主入口 VIP（.100），故障时自动漂移至备用负载节点；<code>dual.portal.edu.cn</code> 同时解析至 .100 与 .101，用于演示双活负载分担。</p>
        </details>
        <details class="faq-card">
          <summary>浏览器打开提示证书不受信任怎么办？</summary>
          <p>本门户使用实训内网自建 CA 签发的服务器证书。请在宿主机按部署手册导入 <code>lab-ca.crt</code> 到受信任的根证书颁发机构后刷新即可。</p>
        </details>
        <details class="faq-card">
          <summary>提交反馈后为什么页面显示「主库读取」？</summary>
          <p>常规浏览公告走 MySQL 从库以分担读压力；提交反馈写入主库后，跳转回执页（<code>/?sent=1</code>）会主动读主库，避免主从复制极短窗口内的读取延迟。</p>
        </details>
        <details class="faq-card">
          <summary>为什么点击监控看板可能无法从外部打开？</summary>
          <p>出于最小暴露原则，Prometheus 9090 端口防火墙仅放行实验宿主机（<code>192.168.100.1</code>），请在授权宿主机浏览器中访问并确保未走外部代理。</p>
        </details>
      </div>
    </section>

    <footer class="site-footer">
      <div class="footer-panels">
        <details>
          <summary>本次访问详情</summary>
          <dl>
            <dt>服务节点</dt><dd><?=escape($node)?></dd>
            <dt>公告读取</dt><dd><?=escape($readStatus)?></dd>
            <dt>服务器时间</dt><dd><time datetime="<?=$responseTime->format(DateTimeInterface::ATOM)?>"><?=$responseTime->format('Y-m-d H:i:s')?>（北京时间）</time></dd>
          </dl>
        </details>
        <details id="probe-panel" hidden>
          <summary>节点轮询实时探测（演示辅助）</summary>
          <div class="probe-box">
            <div class="probe-actions">
              <button type="button" id="run-probe" class="theme">连续探测 6 次</button>
              <span id="probe-status" class="muted-note">顺序请求同源首页（禁用缓存），仅用于页面直观观测；正式 P6 验收仍以 20 次脚本为准。</span>
            </div>
            <div class="probe-table-wrap" id="probe-table-wrap" hidden>
              <table class="probe-table">
                <thead><tr><th>#</th><th>HTTP</th><th>边缘入口</th><th>后端节点</th><th>读路由</th><th>耗时</th></tr></thead>
                <tbody id="probe-body"></tbody>
              </table>
            </div>
          </div>
        </details>
      </div>
    </footer>
  </main>
</body>
</html>
