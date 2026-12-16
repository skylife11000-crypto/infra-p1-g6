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
$sent = ($_GET['sent'] ?? null) === '1';
try {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        if (parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH) !== '/feedback') {
            header('Allow: GET, HEAD');
            http_response_code(405);
            exit('请从意见反馈表单提交。');
        }
        $message = trim((string) ($_POST['message'] ?? ''));
        if ($message === '' || strlen($message) > 600) {
            http_response_code(400);
            exit('请输入 1 至 600 字节的留言。');
        }
        $db = connectDb($config, $config['primary']);
        $stmt = $db->prepare('INSERT INTO feedback(message) VALUES (?)');
        $stmt->execute([$message]);
        header('Location: /?sent=1', true, 303);
        exit;
    }
    $readHost = $sent ? $config['primary'] : $config['replica'];
    try {
        $db = connectDb($config, $readHost);
        $notices = $db->query('SELECT title, body FROM notices ORDER BY id DESC LIMIT 12')->fetchAll(PDO::FETCH_ASSOC);
    } catch (PDOException $e) {
        if ($readHost === $config['primary']) {
            throw $e;
        }
        $readHost = $config['primary'];
        $db = connectDb($config, $readHost);
        $notices = $db->query('SELECT title, body FROM notices ORDER BY id DESC LIMIT 12')->fetchAll(PDO::FETCH_ASSOC);
        error_log("portal read fallback to primary: $node");
    }
    header('X-Portal-DB: ' . ($readHost === $config['primary'] ? 'primary' : 'replica'));
} catch (Throwable $e) {
    error_log('portal database request failed');
    http_response_code(503);
    require __DIR__ . '/portal-errors/503.html';
    exit;
}
$categories = ['校园网络维护' => '网络服务', '课程设计实训' => '教学实训', '图书馆开放安排' => '校园生活'];
if ($sent) {
    $readStatus = '提交回执请求 · 主库读取';
} elseif ($config['primary'] === $config['replica']) {
    $readStatus = '主库读取（单实例）';
} else {
    $readStatus = $readHost === $config['replica'] ? '从库读取' : '从库异常 · 回退主库';
}
$responseTime = new DateTimeImmutable('now', new DateTimeZone('Asia/Shanghai'));
?><!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>校园门户</title>
  <script>
    try {
      if (localStorage.getItem('portal-theme') === 'dark') document.documentElement.dataset.theme = 'dark';
    } catch {}
  </script>
  <link rel="stylesheet" href="/assets/ui/style.css">
  <script src="/assets/ui/portal.js" defer></script>
</head>
<body>
  <a class="skip" href="#notices">跳至公告</a>
  <header class="top"><div class="shell top-inner">
    <a class="brand" href="/"><span class="mark" aria-hidden="true">校</span>校园门户</a>
    <nav aria-label="页面导航"><a href="#notices">公告</a><a href="#feedback">反馈</a><button type="button" id="portal-theme" class="theme" hidden>深色模式</button></nav>
  </div></header>
  <main class="shell">
    <section class="hero" aria-labelledby="welcome">
      <h1 id="welcome">校园公告与反馈</h1>
      <p>查看校园通知，或提交你在使用校园服务时遇到的问题。</p>
    </section>
    <div class="layout">
      <section class="panel" id="notices" aria-labelledby="notices-heading">
        <div class="panel-heading"><h2 id="notices-heading">通知公告</h2><span id="notice-count"><?=count($notices)?> 条</span></div>
        <div id="notice-tools" class="notice-tools" hidden>
          <label>搜索公告<input id="notice-search" type="search" placeholder="输入标题或正文关键词"></label>
          <label>类别<select id="notice-category"><option value="">全部类别</option>
          <?php foreach (array_unique(array_map(static fn ($notice) => $categories[$notice['title']] ?? '其他公告', $notices)) as $category): ?>
            <option><?=escape($category)?></option>
          <?php endforeach; ?>
          </select></label>
        </div>
        <?php if (!$notices): ?><p class="empty">当前暂无公告。</p><?php endif; ?>
        <p id="notice-empty" class="empty" role="status" hidden>没有匹配的公告，请换个关键词或类别。</p>
        <div id="notice-list">
          <?php foreach ($notices as $index => $notice): ?>
            <details class="notice" data-category="<?=escape($categories[$notice['title']] ?? '其他公告')?>" <?=$index === 0 ? 'open' : ''?>>
              <summary><span class="tag"><?=escape($categories[$notice['title']] ?? '其他公告')?></span><span class="notice-title"><?=escape($notice['title'])?></span></summary>
              <p><?=escape($notice['body'])?></p>
            </details>
          <?php endforeach; ?>
        </div>
      </section>
      <section class="panel feedback" id="feedback" aria-labelledby="feedback-heading">
        <h2 id="feedback-heading">意见反馈</h2>
        <?php if ($sent): ?><p class="success" role="status" tabindex="-1">留言已提交，感谢你的反馈。</p><?php endif; ?>
        <p class="intro">报障时可以写明发生时间、操作步骤和页面提示。请勿填写密码或个人信息。</p>
        <form method="post" action="/feedback">
          <label for="message">留言内容</label>
          <textarea id="message" name="message" required maxlength="600" rows="5" aria-describedby="message-limit message-error" placeholder="请描述你遇到的问题"></textarea>
          <div class="form-help"><small id="message-limit">最多 600 字节（约 200 个常用汉字）</small><small id="message-count" hidden></small></div>
          <p id="message-error" class="error" role="status" hidden>留言超过 600 字节，请缩短后再提交。</p>
          <button type="submit">提交反馈</button>
        </form>
      </section>
    </div>
    <footer><details><summary>本次访问详情</summary><dl><dt>服务节点</dt><dd><?=escape($node)?></dd><dt>公告读取</dt><dd><?=escape($readStatus)?></dd><dt>服务器时间</dt><dd><time datetime="<?=$responseTime->format(DateTimeInterface::ATOM)?>"><?=$responseTime->format('Y-m-d H:i:s')?>（北京时间）</time></dd></dl></details></footer>
  </main>
</body>
</html>
