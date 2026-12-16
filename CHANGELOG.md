# Changelog

Each release raises the Version and the Build number in Xcode (target AirconBot, General tab).

## 1.23 (build 24)

- New app icon with a white background. The 24h, the snowflake and the dial are now blue.

## 1.22 (build 23)

- New 24 Hours switch in the Automation section, above Start and End. When it is on, automation runs all day and the start and end times are hidden. With Same as Aircon on, the fan rule also runs all day. Saved Settings keep this switch too.
- AirconBot now notices when the Mac sleeps and wakes. It writes MAC_ASLEEP and MAC_AWAKE to the log, with how long the Mac was asleep, so a gap in the log is easy to explain.
- After the Mac wakes during the automation hours, AirconBot checks the aircon 5 seconds later instead of waiting for the next timer check. It writes WAKE_CHECK to the log when nothing needed changing.
- Check and fix has a new Mac Awake row. It shows a warning when the Mac slept during the automation hours in the last day, with the times, because AirconBot cannot check the aircon while the Mac sleeps.

## 1.21 (build 22)

- Check Now only reads the aircon and shows what it is doing. It no longer changes anything, even during the automation hours. It writes CHECKED to the log. The automatic checks, Reset and Run Now and Fix Problems still follow the automation rules.

## 1.20 (build 21)

- New Saved Settings under Show Descriptions in the Mac section. There are four places to keep your settings, Default and Settings 1, 2 and 3. Pick one, then Load or Save. AirconBot asks before it replaces anything.
- The first time you open this version, the settings you use now are saved as Default.
- Saved settings keep the automation hours, Keep the Aircon On, the fan rule, the lights rule, Check Every, Notify Me About Problems and the log options. The Automation switch and the Mac settings are not saved, so loading never pauses or starts automation.
- Loading or saving writes SETTINGS to the log with the rules that are now in use.

## 1.19 (build 20)

- Fixed "Next check in 0 seconds" staying on screen after the first timer check. The countdown now shows the real time to the next check.
- Refresh Login Status now shows that it is working, which can take up to a minute, and writes LOGIN_REFRESH to the log when it starts and if it fails.
- The aircon server sometimes answers with "500 Internal server error" or leaves readings out for a few seconds, mostly right after a change. AirconBot now tries the reading again up to 3 times, 2 seconds apart, before it reports ERROR or NO_DATA.
- Fixed Refresh Login Status saying you had to sign in when the login still worked. A server hiccup during the refresh no longer counts as a bad login, and if no new login comes back but the current one still works, AirconBot keeps using it.

## 1.18 (build 19)

- The log now records more about the automation.
  - APP_STARTED with the version and the automation rules when AirconBot opens.
  - AUTOMATION_ON and AUTOMATION_PAUSED when you switch Automation on or off, with the rules and the time of the first check.
  - HOURS_STARTED and HOURS_ENDED when the automation hours begin and end, with the aircon state at the end.
  - FIRST_CHECK with the result of the first check after automation starts, even when nothing needed changing.
  - AUTOMATION_RESET when you use Reset and Run Now.
  - INTERVAL and HOURS when you change Check Every or the automation hours.
- Updated the Xcode project to the settings Xcode 27 recommends. This turns on dead code stripping and the recommended compiler warnings.

## 1.17 (build 18)

- When you switch Automation on, the first check now runs 30 seconds later instead of after a whole Check Every interval. Checks then carry on at the usual interval.
- New Reset and Run Now button under Automation in the app and in both menu bar panels. It restarts the automation timer, runs a check straight away, and switches Automation on if it was paused.

## 1.16 (build 17)

- Removed the old script check and the Stop It button. The old 5-minute script is no longer used, so Check and Fix no longer looks for it.

## 1.15 (build 16)

- New app icon. A snowflake sits at the top of a dial with a tick for each hour, around a large 24h, in a set of blues. It is a layered Liquid Glass icon, so macOS adds the glass look and it works in the Default, Dark, Clear and Tinted icon styles.

## 1.14 (build 15)

- Same as Aircon is now on by default, so the fan rule follows the automation hours unless you switch it off.

## 1.13 (build 14)

- New Same as Aircon switch under Set the Fan Speed. When it is on, the fan rule uses the automation Start and End times, and Fan Rule From and Fan Rule Until show those times. When it is off, you set the fan rule hours yourself as before.

## 1.12 (build 13)

- The menu bar panel now fades away when you open the app window from it, instead of disappearing at once.

## 1.11 (build 12)

- Clicking Open AirconBot or Sign In in the menu bar panel now closes the panel, so it no longer covers the app window.

## 1.10 (build 11)

- Changes from the menu bar and the app finish much faster. After sending a change, AirconBot now checks the aircon every 0.5 seconds and stops as soon as it shows the change. Before, it waited 5 seconds between checks.
- The Temperature row in the Full menu bar panel is now called Temp, so it no longer gets cut off.

## 1.9 (build 10)

- "Refresh login now" is renamed "Refresh Login Status".
- All settings, buttons and section titles now use Title Case, for example "Notify Me About Problems" and "Fix Problems".

## 1.8 (build 9)

- The small grey texts under each section are shorter and up to date. The Automation one now also says how often it checks and which mode it keeps the aircon in.
- New Show descriptions switch under Mac. It shows or hides those small texts and is off by default.

## 1.7 (build 8)

- When the window opens, no box is selected anymore. Before, the automation Start time was selected, so a stray key press could change it.

## 1.6 (build 7)

- Menu bar panel is now a single row under Mac, next to Open AirconBot when I log in, instead of a group you open.
- The Full menu bar panel has −0.5°C and +0.5°C buttons and shows the set temperature.
- Check now and Fix are gone from the Full menu bar panel. They are still in the app window.

## 1.5 (build 6)

- Mac moves to the bottom of the window.
- New Menu bar setting under Mac. Choose Full or Simple for the panel that opens from the menu bar icon.
- The Simple panel shows only the current status, the automation details and the automation switch, on Liquid Glass cards. Click the automation details to open AirconBot and change them.

## 1.4 (build 5)

- Check and fix has a Turn on button next to Open at login and Notifications when they are off. For notifications it asks macOS, or opens AirconBot's page in System Settings if macOS won't ask again.
- Turning on "Notify me about problems" also asks macOS for permission.
- The log can delete old entries by itself. It is on by default and keeps 7 days. You can switch it off or type how many days to keep, below the log.

## 1.3 (build 4)

- "Now" is renamed "Current Status". Its first row shows when the next check runs, counting down every second, and the last check time with seconds.
- Automation and the aircon controls come right after Current Status. Check and fix moves to the bottom, below the log.
- Check results only show after you click Run check.
- "Automation on" is renamed "Automation".
- Check every now has a box to type the number of minutes, next to the up and down arrows.

## 1.2 (build 3)

- Check and fix. Checks the internet, the login, the aircon readings, the automation timer, the old script, open at login and notifications.
- Fix problems restarts the timer, gets a fresh login and stops the old script. If it can't sign in by itself, it opens the sign-in window.
- Fixes itself after 3 failed checks in a row.
- Restart AirconBot button, and a Fix button in the menu bar.

## 1.1 (build 2)

- Sign in with your HKUST account inside the app. No other browser or tool needed.
- Signs in again by itself in the background when the website's login runs out.
- Sign out button, and a sign-in prompt when signed out.
- Liquid Glass app icon made in the Icon Composer format (`AppIcon.icon`).
- Version and build shown in the app.

## 1.0 (build 1)

- First version. Automation hours, fan rule, lights rule, check interval, manual control, log, notifications, launch at login.
