# AirconBot

<img src="docs/icon-preview.png" width="128" alt="AirconBot icon">

A small macOS menu bar app for HKUST hall residents on the prepaid aircon system. It keeps your room's aircon cooling on a schedule through the hall aircon website (w5.ab.ust.hk), and lets you control the aircon, fan and lights from your Mac.

This is an unofficial student project. It is not made by or connected with HKUST or Residential Life. It uses the same website you already use, with your own login, and every minute the aircon runs is charged to your own prepaid balance.

## What it does

- **Automation.** Between a start and end time you choose (Hong Kong time), or all day with the 24 Hours switch, it checks the aircon every few minutes. If the aircon is off or on fan only, it switches it to cooling (or fan only, if you choose). It never turns the aircon off.
- **Fan speed.** Optionally keeps the fan at speed 1, 2 or 3 during hours you choose.
- **Lights.** Leave them alone, keep them off, or keep them on while automation runs.
- **How often.** Choose how many minutes between checks (1 to 60).
- **Manual control.** Switch the aircon off, cooling or fan only, set the fan speed, turn the lights on or off, and change the set temperature, from the window or the menu bar.
- **Check and fix.** Checks the internet, login, readings, timer and settings, and fixes what it can, such as getting a fresh login or restarting the timer. It also tries to fix itself after 3 failed checks in a row, and warns you if the Mac slept during the automation hours.
- **Log and notifications.** Every change is written to `~/AirconBot/aircon.log`, and you get a notification if something goes wrong.

## Requirements

- macOS 14 or later
- Xcode 16 or later (Xcode 26 for the Liquid Glass app icon)
- An HKUST hall room on the prepaid aircon system

## Build and run

1. Clone this repository.
2. Open `AirconBot.xcodeproj` in Xcode.
3. Press Run (⌘R). The app signs itself to run on your own Mac, so no Apple developer account is needed.
4. A snowflake (or fan or power) icon appears in the menu bar, and the AirconBot window opens.

To keep it, choose Product › Archive, or copy the built app from Xcode's Products folder into Applications, then turn on **Open AirconBot when I log in** in the app.

## Signing in

Click **Sign In** and log in with your HKUST account in the window that opens. That window shows HKUST's real sign-in pages (the address is shown at the top). You type your password into HKUST's pages, and AirconBot never sees or stores it.

Your privacy stays private. The sign-in window is a small browser built into AirconBot, using Apple's WebKit (the same engine as Safari). It does not open or read your own browser, so your browsing history, saved passwords and other logins are never touched. Its cookies stay on your Mac, inside AirconBot only. AirconBot talks only to HKUST's aircon website (w5.ab.ust.hk) and sends nothing to anyone else, including the developer.

After you sign in, the aircon website gives a short login token. AirconBot saves only that token, in `~/AirconBot/token`, readable only by your account. The website's login runs out after about a day. When it does, AirconBot opens the website again in a hidden window and HKUST single sign on logs you back in by itself, using the cookies saved when you signed in. If HKUST ever asks you to sign in again (for example after a password change), AirconBot notifies you.

**Sign Out** deletes the token and everything the app's web view saved.

## Notes

- Your Mac must be awake and online for automation to run. A sleeping Mac can't check the aircon. To keep it awake, open Terminal and type `caffeinate -i`, then leave that window open (press Control-C to stop). You can also use a free app such as Vorssaint. Keep the lid open, because most Macs still sleep when the lid is closed. Apps that put the Mac to sleep, such as AlDente, also stop the checks. When the Mac wakes, AirconBot checks the aircon again within a few seconds.
- If someone changes the aircon by hand during automation hours, AirconBot puts it back at its next check, following your rules. Pause automation if you want a manual change to stay.
- The website only accepts all settings at once (mode, temperature, fan and lights). AirconBot always reads the current settings first and sends back anything it is not changing. If the website returns incomplete readings, AirconBot skips that check rather than guess.

## Versions

See [CHANGELOG.md](CHANGELOG.md).

## License

MIT. See [LICENSE](LICENSE). This is an unofficial project and comes with no warranty.
