# curl 8.23.0（自带下载器）

- 上游：<https://curl.se/>（源码来自 curl 8.23.0 release）
- HTTP/2：nghttp2 1.71.0，静态链接
- TLS：OpenSSL 3.5.10，静态链接（macOS 上不再依赖 Homebrew 的 dylib）
- 部署地板：macOS arm64 15.0
- 许可：curl（MIT 风格）+ OpenSSL（Apache-2.0）+ nghttp2（MIT）

## 为什么单独打一份

- 位置固定 `<prefix>/sbin/curl`，不链接 `Shore/`：`wave uninstall` 不会把下载能力删掉；
- 和用户的 curl 隔离：PATH 上的 curl 被换掉、被 alias、版本太老都不影响 wave；
- HTTP/2 / `--proto` / `--tls-version` 需要一份行为确定的 curl。

## 安全

- curl 是网络攻击面较大的组件，升级流程必须把它当作普通包看待：有新 CVE 就重打并
  更新安装器里的 sha256。
- 自带 curl 用 OpenSSL，不读 macOS Keychain；`net/curl.py` 在没有
  `SUMMERWAVE_CACERT` 时会给它 `--cacert <certifi>`。企业根证书继续走
  `SUMMERWAVE_CACERT`。

## 产物

`out/curl@8.23.0.<os>-<arch>`，上传到 `SummerwaveOrg/Runtime` 的
`curl-8.23.0` release，安装器通过 `SUMMERWAVE_RUNTIME_DOMAIN` 下载到
`<prefix>/sbin/curl`。四个平台都已构建：`macos-arm64`、`macos-amd64`、
`linux-amd64`、`linux-arm64`。

## 没有 HTTP/3

产物没链 ngtcp2/nghttp3，`--http-version` 只提供 `auto` / `1.0` / `1.1` /
`2` / `2-prior`；`3` 不在可选项里，避免收下参数再报一句 curl 的
"option --http3 ... does not support"。

## 功能取舍（完整清单）


| 开关 | 关掉的功能 | 为什么关 |
| --- | --- | --- |
| `--without-zlib --without-brotli --without-zstd` | Content-Encoding 解压（gzip/br/zstd） | 运行时下载器只走 GitHub HTTPS 原始内容，不需要解压 |
| `--without-libidn2` | IDN 国际化域名 | 我们的域名是 ASCII |
| `--without-libpsl` | Public Suffix List 检查（cookie 域限制） | curl 只做下载，不用 cookie 罐 |
| `--without-librtmp` | RTMP 协议 | 用不到 |
| `--without-libxml2 --without-jemalloc --without-c-ares` | Metalink / jemalloc / 异步 DNS | 用不到；DNS 走系统解析 |
| `--disable-ftp` `--disable-ldap` `--disable-ldaps` `--disable-file` `--disable-tftp` `--disable-telnet` `--disable-dict` `--disable-gopher` `--disable-imap` `--disable-pop3` `--disable-smtp` `--disable-mqtt` `--disable-rtsp` `--disable-smb` | 非 HTTP 协议（FTP/LDAP/FILE/TFTP/Telnet/DICT/Gopher/IMAP/POP3/SMTP/MQTT/RTSP/SMB） | 下载器只需要 HTTP/HTTPS；也减少攻击面 |
| `--disable-app` `--disable-examples` `--disable-python-bindings`（nghttp2 子构建） | nghttp2 自己的程序、示例与 Python 绑定 | 只需要静态库，不随包分发 |
| 未链 ngtcp2/nghttp3 | HTTP/3 | 体积大、收益低；`--http-version` 只到 `2` |

保留：HTTPS（静态 OpenSSL）、HTTP/2（静态 nghttp2）、重定向、断点续传、代理等。
