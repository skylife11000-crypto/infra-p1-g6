# infra-p1-g6 — 校园门户网站高可用集群部署

本仓库为《openEuler 企业级应用实践课程设计》**选题一（校园门户网站高可用集群部署）**的工程配置、自动化脚本与文档交付仓库（覆盖全部必做项 `P1–P14` 及全部加分项 `E1–E5`）。

## 目录结构

```text
infra-p1-g6/
├── conf/           # 各节点服务配置文件（BIND / Nginx / Keepalived / PHP-FPM / MySQL / rsyslog / Prometheus）
├── scripts/        # 基线初始化、分步部署、巡检、备份恢复与核验脚本
├── docs/           # 01–08 通用交付文档及专项交付物（Markdown 源文档）
└── evidence/       # 现场实测截图、原始日志片段与压测/计时原始输出（按 P/E 编号归档）
```

## 提交规范

每完成一个阶段或功能项提交一次，提交信息包含功能编号，例如：
- `feat(base): 完成环境规划与基线初始化脚本`
- `feat(P1-P2): 完成 BIND 正反向解析与主从区域传送`
- `feat(P8): 完成 Keepalived VIP 主备切换`
- `feat(E1): 完成双 VIP 双活负载均衡配置`

## 通用环境约束

- 网段：`192.168.100.0/24`，网关：`192.168.100.1`
- 域名后缀：节点内部 FQDN 统一 `<角色><序号>.lab.local`；业务域名 `www.portal.edu.cn`
- 运维账号：统一 `ops`（`sudo` 提权），禁止 `root` 远程 SSH 登录
- 时间同步：`chronyd` 指向内网时间源（`192.168.100.11`），节点偏差 `<= 1 s`
- 软件源：仅使用内网离线本地 YUM 源，禁用全部公网源

## 业务阶段入口

- 门户域名 `www.portal.edu.cn`，主 VIP `192.168.100.100`。双活入口 `dual.portal.edu.cn`。Windows 宿主机可用 `curl.exe --noproxy "*" --resolve www.portal.edu.cn:443:192.168.100.100 --cacert evidence/E05/lab-ca.crt https://www.portal.edu.cn/` 验证；浏览器演示可使用本组公开 CA。来宾继续使用隔离网段。
- Prometheus 看板为 `http://192.168.100.11:9090/consoles/portal.html`，仅在实验网络开放。
- 顺序与独立复现参考 `docs/部署复现顺序.md`，验收口径和原始证据见 `docs/00-项目验收自检清单.md`。任务书与阶段性 Word、PPT 归档以工作区的 `deliverables/` 为准。
