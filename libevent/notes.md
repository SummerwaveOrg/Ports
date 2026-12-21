
## 功能取舍


| 开关 | 关掉的功能 | 为什么关 |
| --- | --- | --- |
| `--disable-openssl` | `bufferevent_openssl`（TLS 事件缓冲） | 当前唯一消费者 tmux 不用它；开了就要把 openssl 拖进 libevent 依赖面 |

`--disable-samples` / `--disable-libevent-regress` 只是不编示例与回归测试，不是功能缺失。
