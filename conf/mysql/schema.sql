CREATE DATABASE IF NOT EXISTS portal CHARACTER SET utf8mb4;
USE portal;
CREATE TABLE IF NOT EXISTS notices (
    id BIGINT UNSIGNED PRIMARY KEY,
    title VARCHAR(150) NOT NULL,
    body TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS feedback (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    message VARCHAR(600) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT IGNORE INTO notices (id,title,body) VALUES
(1,'图书馆开放安排','本周阅览区按常规时段开放。'),
(2,'课程设计实训','请各组在实训环境中完成项目部署、测试及故障演练。'),
(3,'校园网络维护','变更期间请提前保存正在进行的工作。');
