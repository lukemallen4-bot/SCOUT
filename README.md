# SCOUT

Method-based troubleshooting for maintenance techs and engineers.

**[Open the SCOUT app →](https://lukemallen4-bot.github.io/SCOUT/app/)**

On a phone, open the link, then add it to your Home Screen (iPhone: Share → Add to Home Screen) to use it like an app.

SCOUT is a five-step way to find a fault instead of guessing at it:

| Step | What you do |
| --- | --- |
| **S · Secure** | Lock out and verify zero energy. Check the basics: power, fuses, air, E-stops, guards, fault history. |
| **C · Clarify** | One machine, one symptom. Write down the exact fault code. |
| **O · Observe & compare** | Good vs bad. If the twin machine has it too, look upstream. If the twin is fine, it's this machine. |
| **U · Uncover changes** | What changed? Parts, settings, product, maintenance, weather. |
| **T · Test & track** | Quickest safe check first. Split the signal path in half. Fix it and log what worked. |

## The SCOUT Troubleshooting Coach

`app/index.html` is a phone-friendly web app that walks you through SCOUT.

- **Quick** mode is for techs at the machine: tap-to-answer questions that build a "look here first" checklist.
- **Advanced** mode is for engineers: the same five steps with an is / is not comparison, a cause test matrix, verification and prevention.
- **Home** lists cases in progress and recent fixes, with search.
- **Copy report** produces a plain-text report for a work order or shift log.

### Running it

It's a single HTML file with no build step. Open `app/index.html` in a browser, or host it with GitHub Pages (Settings → Pages → deploy from the `main` branch).

Cases are saved in the browser on each device. When the app runs as a Claude artifact, cases also sync across devices through your Claude account.
