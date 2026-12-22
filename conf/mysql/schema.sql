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
(1,'图书馆开放安排','本周阅览区按常规时段开放，自习座位请按现场标识有序使用。'),
(2,'课程设计实训','请各组在实训环境中完成项目部署、性能压测及故障演练，并保留带主机名与时间戳的原始日志。'),
(3,'校园网络维护','变更期间请提前保存正在进行的工作，如遇短时抖动请稍候刷新或通过右侧意见反馈报障。'),
(4,'期末实训答辩与验收须知','请各项目组在答辩前核对 7 台节点时间同步、双 VIP 归属、MySQL 主从状态及门户 HTTPS 访问，准备好 10 分钟演示环境与原始验收材料。'),
(5,'内网 HTTPS 证书信任指引','实训门户已全面启用 TLS 1.2/1.3 强制加密访问。首次在实验宿主机浏览器打开前，请按部署手册导入实验根证书以确保地址栏锁标正常显示。'),
(6,'实训环境安全与账号管理规范','集群节点统一使用 ops 密钥登录并禁用 root 远程 SSH，请妥善保管个人私钥与数据库凭据，切勿将敏感文件提交至代码仓库。');
