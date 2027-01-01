# Bearing privacy policy

Bearing doesn't sell your data or show ads. Without a Google sign-in, your plan stays on your Mac or iPhone. With one, it also syncs, as described below.

**Your data** is kept on your device, with sign-in tokens and your own API keys in your Keychain. The web app keeps the keys you give it in that browser.

## Sync

Sync starts when you sign in with Google on your Mac or iPhone.

- **What is uploaded:** everything you keep in Bearing. That means goals, tasks, time blocks, focus sessions, habits, notes, journal, reviews, coach chats, settings, your Bearing sign-in keys, and your name, email address and photo. Your Google tokens and AI provider keys are not uploaded.
- **Where it is stored:** in Google Cloud Firestore in the United States, under your email address. Google encrypts it in transit and at rest. It isn't end-to-end encrypted.
- **Who can read it:** you, the Bearing server that runs the web app, coach, agent connections and emails, and the developer, who runs the database.
- **How to delete it:** sign out of Google in Bearing on every device, then email tapariapurv@gmail.com from the address you signed in with. Signing out stops syncing but doesn't delete the cloud copy.

## Other data

**Google Calendar.** If you sign in with Google, Bearing reads your calendar list and reads, creates, changes and deletes events, so that your calendar and time blocks stay in sync. Events go directly between your device and Google. Time blocks are also part of sync. Bearing's use of information received from Google APIs follows the [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy), including the Limited Use requirements. Google data goes to an AI provider only for the coach and for finding tasks, as described next.

**Coach.** When you ask the coach something, your question and the parts of your plan, calendar and journal it needs go to the AI you chose. The built-in one, Bearing AI, sends them through Bearing's server and Vercel to Claude. With your own key they go to that provider, and with a local model they stay on your Mac. When Bearing looks for tasks, it also sends the sender, subject and preview of recent Gmail messages, event notes and meeting notes to that AI.

**Usage data.** Bearing's server records download clicks, whether its emails are opened or clicked, and the size and speed of Bearing AI requests, under a scrambled form of your email address. This goes to PostHog and never includes what you wrote.

**Other services** you connect, such as Todoist or an AI provider, receive only what they need, under their own terms. The Mac and iPhone apps contact them directly. The web, Windows, Linux and Android apps go through Bearing's server, which passes requests on without storing them.

**Removing access.** Click Disconnect in Settings > Connections, or remove Bearing at [myaccount.google.com/permissions](https://myaccount.google.com/permissions). Deleting the app's data folder removes your local data. To delete the synced copy, see [Sync](#sync).

**Questions:** tapariapurv@gmail.com
