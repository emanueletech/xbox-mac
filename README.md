<p align="center">
  <img src="docs/banner.svg" alt="Xbox + Mac: one ultrawide monitor, your Mac and your Xbox side by side or one at a time" width="100%" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26+-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 26 or later" />
  <img src="https://img.shields.io/badge/Apple_Silicon-required-8E8E93?style=for-the-badge" alt="Apple Silicon required" />
  <img src="https://img.shields.io/badge/SwiftUI-Liquid_Glass-9A5CFF?style=for-the-badge&logo=swift&logoColor=white" alt="SwiftUI with Liquid Glass" />
  <img src="https://img.shields.io/badge/Philips-499P9H-35D862?style=for-the-badge" alt="Philips 499P9H" />
  <img src="https://img.shields.io/badge/license-PolyForm_NC-555?style=for-the-badge" alt="PolyForm Noncommercial license" />
</p>

<p align="center">
  <b>One click instead of a trip through the monitor's menu.</b><br />
  A small Mac app for the Philips 499P9H (49", 32:9) shared by a Mac and an Xbox:<br />
  it splits the screen, gives it back, and turns the console on and off.
</p>

<p align="center">
  <a href="#-quick-start"><img src="https://img.shields.io/badge/▶_QUICK_START-35D862?style=for-the-badge" alt="Quick start" /></a>
  <a href="#-how-it-works"><img src="https://img.shields.io/badge/🔧_HOW_IT_WORKS-2F6BFF?style=for-the-badge" alt="How it works" /></a>
  <a href="#-italiano"><img src="https://img.shields.io/badge/🇮🇹_ITALIANO-555?style=for-the-badge" alt="Italiano" /></a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="49%" alt="The window: Mac only, Xbox + Mac, Xbox only; the Xbox is on" />
  <img src="docs/screenshot-off.png" width="49%" alt="The same window with the Xbox off and the Turn on button" />
</p>

---

## 🖥️ What it does

| | |
|---|---|
| 🍎 **Mac only** | The Mac takes the whole screen, 5120×1440. |
| 🎮 **Xbox + Mac** | Picture-by-picture: Xbox on the left, Mac on the right, each one a sharp 2560×1440. |
| 🔁 **Swap** | Swaps the two halves, and remembers the side you chose for next time. |
| 🕹️ **Xbox only** | The Xbox takes the whole screen. |
| ↩️ **Back by itself** | Turn the console off from the app and the screen goes back to the Mac first. Turn it off from the controller and, with the app open, the screen follows after 30 seconds. |
| 🟢 **Xbox status** | Shows whether the console is on, read from the network. |
| ⏻ **Turn on / off** | Wakes the console, alone or together with a screen mode, and turns it off. It goes through Xbox Live, like the Xbox phone app, after a one-time Microsoft sign-in. |

At the bottom of the window, a **Liquid Glass slider** like the one in System Settings sets how see-through the controls are, from clear to dark, and a picture button puts an image of your own behind them. You can also drop an image on the window, then move, enlarge and blur it from the same button.

The window reads the real state of the monitor every time it opens, so it always shows what is on screen, also after you used the monitor's own buttons. English and Italian, following the system language.

## ✅ Requirements

- **Philips 499P9H** with DDC/CI on (it is by default). Other Philips monitors of the same family may use the same codes: untested.
- A Mac with **Apple Silicon** and **macOS 26** or later, plugged into the monitor's **USB-C** port.
- The **Command Line Tools**: `xcode-select --install`. Xcode is not needed.
- An **Xbox** on an HDMI port, on the same network as the Mac: the app sees on the network whether it is on. The monitor refuses an input with no signal, so the two modes that show the Xbox need the console on.

## ▶ Quick start

```sh
git clone https://github.com/emanueletech/xbox-mac.git
cd xbox-mac
./build.sh
```

`build.sh` compiles everything and installs **Xbox + Mac** into `/Applications`. Then, once:

1. **Monitor.** In the monitor's own menu, open **PBP**, turn it on and set **PBP Input** to **USB-C**, then turn PBP off again. The right half cannot be set from the Mac: the monitor remembers this choice.
Open the app and pick a tile. That is all it takes to switch the screen; turning the console on and off needs the [extra setup below](#-turning-the-xbox-on-and-off). The first time, macOS asks to let it find devices on the local network: allow it, or the Xbox row stays on *Off*.

## ⏻ Turning the Xbox on and off

Current consoles no longer wake from a packet on the home network (I tried both forms of the SmartGlass power-on packet and a classic Wake-on-LAN: nothing). What works is what the Xbox phone app does: a command sent through Xbox Live. That takes a Microsoft sign-in, once.

1. **Console.** *Settings → General → Power options →* **Sleep**, and *Settings → Devices & connections → Remote features →* **Enable remote features**. The *Test remote play* button on that page tells you if anything is in the way.
2. **Live ID.** With the console on, ask for its Live ID and put it in the settings file that `build.sh` created:

   ```sh
   "/Applications/Xbox + Mac.app/Contents/Resources/monitor.sh" find
   # 192.168.1.20  XBOX  F4000XXXXXXXXXXX
   open -e ~/.config/xbox-mac/config.sh      # set XBOX_ID
   ```
3. **Client ID.** Xbox Live only accepts sign-ins from an app registered with Microsoft. Register one in the [Microsoft Entra admin center](https://entra.microsoft.com) (*App registrations → New registration*): account type **Personal Microsoft accounts only**, platform **Mobile and desktop applications** with the redirect URI `http://localhost:8888/auth/callback`. Put its *Application (client) ID* in `XBL_CLIENT_ID`. Microsoft now wants an Azure directory for this, which a plain personal account does not have: signing up for Azure (free) gives you one.
4. **Sign in.** Press **Sign in** in the Xbox row of the app: the browser opens on Microsoft's page, and comes back by itself. From then on the row shows **Turn on** or **Turn off**.

The sign-in is kept as a refresh token in your login keychain (item `xbox-mac`); `monitor.sh login` and `xbl logout` do the same from the Terminal. Nothing is sent anywhere but to Microsoft.

## ⚙️ Settings

`~/.config/xbox-mac/config.sh` ([example](./config.example.sh)):

| Setting | Meaning |
|---|---|
| `XBOX_ID` | Live ID of the console. Needed only to turn it on and off. |
| `XBL_CLIENT_ID` | Client ID of your app registration, for the Xbox Live sign-in. |
| `XBOX_IP` | Its IP address. Optional: the console is reached by broadcast too. |
| `XBOX_INPUT` | Monitor input of the Xbox: `17` HDMI 1, `18` HDMI 2. |
| `MAC_INPUT` | Monitor input of the Mac: `16` USB-C, `15` DisplayPort. |
| `XBOX_CHECK` | `0` skips the check that the console is on, for a console the Mac cannot see on the network. |
| `BACKGROUND` | Path of a picture of your own to put behind the window, instead of the drawn backdrop. The same can be done from the window, with the small picture button at the bottom right. The controls are the system's Liquid Glass, so they pick up its colours. |

If the Xbox half stays black with the console on, swap `17` and `18`: some units number the two HDMI ports the other way round.

## ⌨️ Command line

Everything the window does is one script, usable from the Terminal, a keyboard shortcut or Shortcuts:

```sh
alias xm='"/Applications/Xbox + Mac.app/Contents/Resources/monitor.sh"'
xm split      # mac | split | xbox
xm swap       # swap the two halves (in split mode)
xm status     # mac, split, xbox or unknown
xm sides      # xbox-mac or mac-xbox, left to right
xm console    # on | off
xm wake       # turn the Xbox on (xm off turns it off; xm login signs in to Xbox Live)
xm find       # consoles that are on: IP, name, Live ID
```

`ddc`, next to it, is a tiny DDC/CI tool: `ddc get 10`, `ddc set 10 80` (brightness), `ddc caps`, `ddc dump`.

## 🔧 How it works

The Mac talks to the monitor over **DDC/CI** through the USB-C cable, using the private `IOAVService` calls that Apple Silicon needs.

| VCP code | What it is on the 499P9H |
|---|---|
| `A5` | Window mode. Write `512` for PBP, `0` for one screen. It reads back `256` / `0`: the only state the monitor reports reliably. |
| `60` | Input of the left window, or of the whole screen. |
| `E0` | That same input, read-only, numbered 1–4 (HDMI 1, HDMI 2, DisplayPort, USB-C). |
| `F6` | Write `1` to swap the two windows. PBP only. |

Three things that cost an afternoon:

- **Every write is sent twice.** On Apple Silicon the first I2C write of a burst is dropped.
- **The monitor goes deaf for 2–3 seconds** while it changes mode, so the script waits for `A5` to confirm.
- **A write can be acknowledged and still be lost** while the monitor is busy, so each one is repeated until the value reads back.
- **PBP comes up with the current input on the left** and, on the right, the input the monitor remembers. Changing the left one afterwards shows the same picture on both halves for seconds. So the script keeps on the right whatever is *not* on the single screen, and swaps when the sides are the wrong way round: every picture on the way is a real split.
- **The right half cannot be read.** The script keeps track of it in `~/.config/xbox-mac/state` and updates it at every swap, after checking on `E0` that the swap really happened.
- **An input with no signal is refused.** With the console off the monitor ignores input changes and swaps, which is why the app checks the Xbox first.

The Xbox answers a **SmartGlass** discovery request on UDP 5050 when it is on, which is how the app knows its state (and its Live ID). Power goes through Xbox Live instead: a Microsoft sign-in, a user token and an XSTS token, then a `WakeUp` or `TurnOff` command posted to `xccs.xboxlive.com`. That part is `xbl.swift`.

The window is one SwiftUI file with Liquid Glass tiles, built with `swiftc` alone.

## 🩺 Troubleshooting

| Symptom | Fix |
|---|---|
| "The monitor is not answering" | Wait a few seconds and reopen: it does not answer while it changes mode. Check that DDC/CI is on in the monitor's menu. |
| The same picture on both halves | The script lost track of the right half, usually after a change made with the monitor's buttons. Tell it what the right half shows: `xm right mac` or `xm right xbox`, then pick *Xbox + Mac* again. |
| The Xbox half is black | Swap `XBOX_INPUT` between `17` and `18`. |
| The Xbox is always *Off* | Allow the app in *System Settings → Privacy & Security → Local Network*. |
| "The Xbox is off: turn it on, then try again" | The monitor would refuse an input with no signal, so nothing was changed. Turn the console on and pick the mode again. If the console is on but the Mac cannot see it on the network, set `XBOX_CHECK=0`. |
| The Xbox row only shows **Sign in** | `XBL_CLIENT_ID` is empty, or the sign-in was never done: see [Turning the Xbox on and off](#-turning-the-xbox-on-and-off). |
| *Turn on* does nothing | The console must be in **Sleep**, with remote features enabled, and signed in with the same Microsoft account. A console in *Shutdown (energy saving)* cannot be reached. `XBL_DEBUG=1 xm wake` prints Xbox Live's full answer. |
| "Xbox Live cannot reach the console" | Xbox Live took the command but could not push it to the sleeping console (`ErrorCallingWNS`): that channel goes stale now and then. Turn the console on by hand and off again from the app; if it still fails, hold its power button for 10 seconds and unplug it for 30. |
| The Mac drops to 30 Hz at full width | In the monitor's menu set *USB → USB-C setting* to **High Resolution**. |

## 🙏 Credits

The PBP codes come from [andreiribas/499p9h-ddc](https://github.com/andreiribas/499p9h-ddc) (Linux) and from [ddcutil issue #163](https://github.com/rockowitz/ddcutil/issues/163). The Xbox Live calls follow [homebridge-xbox-tv](https://github.com/grzegorz914/homebridge-xbox-tv).

## Disclaimer

An independent project, not affiliated with Philips, TP Vision, Microsoft or Apple. Xbox, Mac and the other names are trademarks of their owners. It writes settings to your monitor over DDC/CI: use it at your own risk.

## License

[PolyForm Noncommercial 1.0.0](./LICENSE).

---

## 🇮🇹 Italiano

App per Mac che comanda il monitor **Philips 499P9H** condiviso tra un Mac (USB-C) e una Xbox (HDMI): con un clic mette **solo il Mac**, **Xbox + Mac** affiancati (Xbox a sinistra, Mac a destra, con un tasto per scambiare i lati) o **solo la Xbox**, mostra se la console è accesa e la accende. L'interfaccia è in italiano se il Mac è in italiano.

**Installazione:** servono un Mac Apple Silicon con macOS 26 o successivo e i Command Line Tools (`xcode-select --install`). Poi `git clone https://github.com/emanueletech/xbox-mac.git`, `cd xbox-mac`, `./build.sh`: l'app finisce in Applicazioni.

**Da fare una volta sola:**

1. Nel menu del monitor, **PBP → Ingresso PBP → USB-C** (la metà destra non si imposta dal Mac: il monitor la ricorda), poi spegni di nuovo il PBP.
2. Per accendere e spegnere la Xbox dal Mac: sulla console *Impostazioni → Generali → Opzioni risparmio energia →* **Sospensione** e *Dispositivi e connessioni → Funzionalità remote →* **Abilita funzionalità remote**. Con la console accesa, lancia `"/Applications/Xbox + Mac.app/Contents/Resources/monitor.sh" find` e copia il Live ID in `XBOX_ID` dentro `~/.config/xbox-mac/config.sh`. Poi serve il *client ID* di un'app registrata presso Microsoft in `XBL_CLIENT_ID` (vedi la sezione in inglese) e un accesso con il tasto **Accedi** dell'app: l'accensione passa da Xbox Live, perché le console attuali non si svegliano più dalla rete di casa.

Al primo avvio macOS chiede il permesso per la rete locale: va concesso, altrimenti la Xbox risulta sempre spenta. Se la metà della Xbox resta nera, scambia `17` e `18` in `XBOX_INPUT`. Se l'app dice che *Xbox Live non raggiunge la console*, accendi la Xbox a mano e rispegnila dall'app: da lì torna ad accendersi.
