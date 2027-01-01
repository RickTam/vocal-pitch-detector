# 音调仪官网

介绍页、用户协议、隐私协议和联系我们。项目使用 Next.js，并通过 OpenNext 部署到 Cloudflare Workers。

## 本地运行

```bash
cd web
pnpm install
pnpm dev
```

打开 [http://localhost:3000](http://localhost:3000)。

## 页面

| 页面 | 中文 | 英文 |
| --- | --- | --- |
| 官网介绍 | `/` | `/en` |
| 用户协议 | `/terms` | `/en/terms` |
| 隐私政策 | `/privacy` | `/en/privacy` |
| 联系我们 | `/contact` | `/en/contact` |

App Store 的简体中文和繁体中文页面使用中文链接，其他地区使用英文链接。

## 部署到 Cloudflare

需要已登录的 Cloudflare 账号。

```bash
cd web
pnpm preview
pnpm deploy
```

`pnpm preview` 会先构建，再在本地 Workers 运行时预览。`pnpm deploy` 会发布到 Cloudflare Workers。
