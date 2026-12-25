# Contributing

Bug reports and fixes are welcome. For anything larger, please open an issue
first, so we can agree on it before you spend time on it.

- **Reporting a bug:** say which source or screen it's about, what the panel
  or display says, and your macOS version. Never paste a token or the contents
  of a keychain item.
- **Changing code:** [docs/development.md](docs/development.md) covers building
  and testing. Before opening a pull request, run `mac/scripts/test.sh`,
  `pio test -e native` in `firmware/`, and `npm run check` in `streamdeck/`. CI
  runs them all.
- **Rules that exist twice:** pace, colours and formatting are in both the Mac
  app and the firmware, and colours are in the Stream Deck plugin too. Change
  them all, or they'll disagree.
- **Changing how something looks:** change its mockup in `docs/mockups/` first,
  and show it in the issue.
- **Where code comes from:** send only code you may license under
  [MIT](LICENSE). Please don't copy from Clawdmeter, which has no licence.
