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

## Company workspaces (optional)

Companies can sign in with their work email and share cases with coworkers, and only coworkers. Security is enforced in the database with row-level security, not just in the app. A person can only ever read their own company's cases, whatever page they load.

- **Sign-in:** a one-time code sent to the person's work email. No passwords.
- **Who gets in:** anyone whose verified email matches the company's domain (`@acmefoods.com`), plus anyone the company invites (contractors). Public domains like gmail.com can't be a company domain.
- **Roles:** *tech* reads all company cases and edits their own. *Lead* edits anyone's. *Admin* also manages members and invites.
- **Shared devices:** signing out wipes the company's cached cases from that device.

### Setup (one time)

1. **Create a Supabase project** at [supabase.com](https://supabase.com) (the free plan is fine to start).
2. **Create the tables and security rules:** SQL Editor → New query → paste all of [`supabase/schema.sql`](supabase/schema.sql) → Run.
3. **Show a code in the sign-in email:** Authentication → Emails → Templates → *Magic Link*. Put `{{ .Token }}` in the message, for example `Your SCOUT code is {{ .Token }}`.
4. **Set up email sending:** Authentication → Emails → SMTP Settings. Add a custom SMTP provider (Resend, Brevo, SendGrid…). Without one, Supabase only sends sign-in emails to your own Supabase team.
5. **Point Supabase at the app:** Authentication → URL Configuration → Site URL = `https://lukemallen4-bot.github.io/SCOUT/app/`.
6. **Connect the app:** Project Settings → API. Copy the Project URL and the `anon` `public` key into [`app/config.js`](app/config.js) and commit. The anon key is safe to publish: the security rules decide what it can see.

### Adding a customer

In the SQL editor:

```sql
insert into public.companies (name, email_domain) values ('Acme Foods', 'acmefoods.com');
```

Once their first person has signed in, make them the admin:

```sql
update public.members set role = 'admin' where email = 'jane@acmefoods.com';
```

More examples, like inviting a contractor or making a company invite-only, are at the bottom of `schema.sql`.

### Testing the security rules

`tests/rls.test.mjs` runs the schema in an in-memory Postgres (PGlite) and checks 27 rules, such as "a RivalCo user can't see Acme's cases" and "a tech can't edit a coworker's case":

```sh
cd tests && npm install && npm test
```
