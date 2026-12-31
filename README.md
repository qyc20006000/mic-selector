# mic-selector

MicBar, a macOS menu bar app that picks your microphone by priority. The menu bar shows which microphone is in use. The interface is in Chinese.

- Drag microphones into order. The highest one that is connected becomes the default input.
- Click 使用 to switch temporarily, and 恢复自动 to go back to the priority order.
- If a newly connected device (such as AirPods) takes over the default input, MicBar switches it back.
- Disconnected microphones keep their place in the list. New ones are added at the end.

## Install

Requires macOS 13 or later and Apple's command line tools (`xcode-select --install`).

```
./install.sh
```

This builds the app, installs it to `/Applications/MicBar.app` and starts it. To start it at login, tick 登录时自动启动 in the panel.

## Uninstall

Turn off 登录时自动启动, quit MicBar, then move `/Applications/MicBar.app` to the Trash.
