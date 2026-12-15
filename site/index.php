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
    $readHost = isset($_GET['sent']) ? $config['primary'] : $config['replica'];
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
    exit('校园门户暂时不可用，请稍后重试。');
}
?><!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>校园门户</title><link rel="stylesheet" href="/assets/style.css"></head>
<body><header><h1>校园门户</h1><p>通知公告与意见反馈</p></header>
<main><section class="card"><h2>通知公告</h2>
<?php foreach ($notices as $notice): ?>
<article><h3><?=escape($notice['title'])?></h3><p><?=escape($notice['body'])?></p></article>
<?php endforeach; ?></section>
<section class="card"><h2>意见反馈</h2>
<?php if (isset($_GET['sent'])): ?><p role="status">留言已提交。</p><?php endif; ?>
<form method="post" action="/feedback"><label for="message">留言内容</label>
<textarea id="message" name="message" required maxlength="200" rows="4"></textarea>
<button type="submit">提交</button></form></section>
<p class="muted">服务节点 <?=escape($node)?></p></main></body></html>
