# Design brief: Bearing for iOS

You are designing the iOS version of **Bearing**: a personal planning and focus app built around "seasons". A season is a fixed stretch of weeks with a short list of ranked goals. Each day follows a loop of Plan, Focus and Reflect, with an AI coach that can read your data and change it on request.

This brief lists everything the app does: every screen, control, state and message. It says nothing about how anything should look or be laid out; those decisions are yours. Where exact wording is given, it is the app's current text and you can change it.

---

## 1. Platforms and surfaces

- iPhone. When the iPhone is closed, navigation is a bottom tab bar that shrinks as you scroll.
- iPad, and iPhone Duo when opened flat. Navigation becomes a sidebar, and several screens switch to two columns.
- Home Screen widgets: small, medium and large.
- Lock Screen widgets: circular, rectangular and inline.
- StandBy.
- A Live Activity for the running focus session, shown on the Lock Screen and in the Dynamic Island (expanded, compact and minimal).
- Haptic feedback on key actions (starting a focus session, checking off a task).
- A sound plus a short celebration when a task is checked off.
- Deep links: `bearing://today`, `bearing://tasks`, `bearing://focus`, `bearing://coach`.
- System permissions it asks for:
  - microphone and speech recognition (voice notes, dictation)
  - full calendar access
  - full reminders access
  - notifications (alerts and sounds)

---

## 2. First launch (Welcome)

Shown when there is no profile yet.

- App icon, "Welcome to Bearing" and a one-line tagline.
- Three feature points:
  - "Seasons, not resolutions"
  - "Plan, Focus, Reflect"
  - "Honest accountability"
- **Continue with Google**. Sign-in happens in the browser, and the app shows a waiting state: "Finish signing in in your browser…".
- **Continue without an account**, available only in builds where Google sign-in isn't set up.
- Footnote: "Signing in connects your Google Calendar. Everything else stays on your devices."
- After sign-in, if the user has no goals yet, **Season Setup** opens automatically (section 13).

---

## 3. Navigation

Main destinations: **Today, Tasks, Focus, Coach, More**.

**More** contains:
- Week
- Goals
- Journal
- Capture
- Insights (Stats)
- Classes & Projects
- Settings

Global behaviour:
- The Today screen has the user's avatar, which opens Settings.
- Modal flows that can open from anywhere: Season Setup, Daily Sync (planning) and Reflect.
- When the app comes to the foreground, it syncs Todoist and pulls account data. When it goes to the background, it saves.
- Whenever the focus state changes, the app updates the Live Activity and the widget data.

---

## 4. Today

1. **Header**: today's date, then "Good morning / afternoon / evening, {Name}".
2. **Score**:
   - Day score as a percentage, labelled "of today done". It is focused time ÷ planned time.
   - A progress indicator.
   - Three stats: time focused, time planned, tasks due today.
3. **Now / Up Next**: the current or next time block, with its title and time range, and **Start Focus**.
4. **Focus in progress**: replaces item 3 while a session is running.
   - State label: FOCUSING or BREAK.
   - Session title and a live timer.
   - **Open timer**.
5. **Due today**: tasks due today.
   - Each task has a check-off control showing its priority, plus its title and linked goal.
   - Inline quick-add: "Add a task for today".
   - Empty state: "Nothing due. Pick something from Tasks, or enjoy the space."
6. **Daily loop**: three steps (Plan, Focus, Reflect), each marked done when complete.
   - Tapping Plan opens Daily Sync (section 12).
   - Tapping Reflect opens Reflect (section 14).
7. **Today's timeline**: a row showing how many blocks are planned. It opens the **Day view** (section 6).

On iPad and an open Duo the screen uses two columns. One holds Score, Now and Loop; the other holds Due today and the Timeline.

---

## 5. Tasks

**Task system**: the user picks one of:
- **Goals** mode: tasks belong to goals.
- **Classes & Projects** mode: tasks belong to classes or projects, and classes can have sub-projects.

**List controls**
- Saved-view chips to switch between saved filters.
- An add-task field.
- A view options menu:
  - Group by:
    - None
    - Due date: Overdue / Today / Tomorrow / Next 7 days / Later / No date
    - Class or project
    - Priority
    - Goal (unassigned tasks go to "Inbox")
  - Sort by: Due date, Priority or Title.
  - Show or hide done tasks.
  - **Save as View**: a name plus one of 10 icons.
  - **Update View** and **Delete View** for saved views.
- Sectioned list. Empty state: "No tasks here".
- Todoist sync status with **Sync Now**.

**Task row**
- Check-off control. Done tasks show as completed.
- Metadata:
  - due date, flagged when overdue
  - labels
  - goal tag
  - number of attached resources
- Time-block menu:
  - schedule 30, 60, 90 or 120 minutes at the next free slot
  - or "Choose on the Week…", to place it manually
- Long-press actions: Edit, Start Focus, Delete.
- Tasks can be dragged onto a time slot in the Week or Day view.

**Task editor**
- Title and notes.
- Class or project, and sub-project.
- Priority (P1–P4).
- Due date, which can be switched on or off.
- Resources: paste links.
- Cancel and Save.

**The next free slot** respects the user's day start and end (9:00–19:00 by default), existing blocks and calendar events.

---

## 6. Week and Day (calendar)

The same view works in two modes: Day, and Week.

**Header**
- Previous and next.
- Jump to Today or This week.
- **Plan**: the AI drafts a plan and shows it in **Suggested Week**. That sheet lists each proposed change with a checkbox, then **Apply Selected**.

**Grid**
- 24-hour grid that auto-scrolls to the current hour.
- A now-line with a time label.
- In Day mode, **Planned** and **Actual** columns sit side by side (what was scheduled vs. what was focused).
- Calendar events from Google or Apple are shown in side-by-side lanes when they overlap.
- Double-tap empty space to create a "New block".
- Drop a task on a slot to schedule it.

**Time block**
- Tap to see details. Double-tap to edit.
- Drag to move; it snaps to the hour, and in Week mode to the day.
- Drag the bottom edge to change the length.
- Long-press actions:
  - Start Focus
  - Edit
  - Mark as Energizing or Draining
  - Delete

**Block details**
- Start Focus.
- Mark as done.
- Type and linked goal.
- Time and date.
- Energy tag.
- Edit and Delete.

**Block editor**
- Title, start and end.
- Cancel, Delete and Save.

**Calendar event details**
- Title and time.
- **Join meeting**, when there is a link.
- Location, which opens Maps.
- Number of attendees, attachments and notes.
- **Counts toward**: link the event to a goal or class, so its time counts toward that goal.
- **Open in Google Calendar**.

New blocks are saved to the calendar the user picks in Settings.

---

## 7. Focus

**Setup**
- Timer mode: **Stopwatch**, **Timer** or **Pomodoro**.
- "What are you focusing on?" text field.
- **Suggest**: the AI proposes what to focus on.
- Goal picker.
- Length settings:
  - Timer: 5–240 minutes.
  - Pomodoro: focus 5–120 minutes, break 1–30 minutes, rounds 1–8.
- **Start Focus**.

**Running**
- Countdown or elapsed time, with progress.
- In Pomodoro mode, "Round X of Y".
- Pause and Resume.
- **Skip Break**, during breaks.
- **End Session**.
  - Ending early starts a short countdown, "Ending in Ns", during which the user can still choose **Stay Focused**.

**After a session**: a summary of time focused, time paused, distractions and session quality.

**Sound**, in a section the user expands:
- Music source:
  - Library
  - My folder
  - Spotify (opens a link)
  - Apple Music (a playlist field)
  - Silence
- Style picker.
- Play/pause, next track, what's playing now, and volume.
- "Play when a session starts".
- Soundscapes mixer: one level control per ambient sound.

**Outside the app**: the session continues as a Live Activity (section 16).

---

## 8. Coach (AI chat)

**Header actions**
- **Turn into goals**: convert the conversation into goals.
- **Memory**: a list titled "What the coach remembers". Each fact has a forget action.
- **New chat**.

**Empty state** with starter prompts:
- "Plan my afternoon"
- "Reschedule what I didn't finish"
- "Which goal should I drop?"
- "Write a one-page plan for my top goal"

**Conversation**
- Messages from the user and the coach.
- Coach replies stream in and support rich text (markdown).
- A coach reply can propose actions, such as creating or moving blocks, adding tasks or editing goals.
  - The proposals are listed with an **Apply** button.
  - Once applied, they show "Applied".

**Composer**
- Placeholder: "Ask anything, or tell it what to change…".
- Voice dictation: a record/stop toggle, then a "Transcribing…" state.
- Send.

**Coach context**: the coach can see goals, tasks, blocks, sessions and reflections. It can see the journal only if the user allows it.

---

## 9. Goals and Season

**Season**
- Compass: a free-text field for the user's long-term direction.
- Season name and start date.
- "Day X of Y, ending {date}".
- **Plan a New Season**: opens Season Setup.

**Goals**
- **Set Goals with the Coach**.
- **Add Goal**.
- A warning when there are more than three goals.
- Each goal card shows:
  - title
  - tier: Core / Secondary / Support area
  - status: Not reviewed / On track / Adjust / Off track
  - the coach's note
  - planned hours vs. weekly target
  - time focused
  - plan strength
  - "Done when" (the metric)
  - a trajectory chart of weekly hours against the target
  - **Edit**

**Plan strength** is a score out of 100:
- has a "why": 15
- has a "done when": 15
- has a next step: 20
- has time scheduled: 50

**Goal editor**
- Title.
- Why.
- Done when.
- Color: one of 8.
- Weekly hours target.
- Notes.
- Cancel, Save and Archive.

**Empty state** when there are no goals: "Set Up Your Season" and "Talk It Through with the Coach".

---

## 10. Journal

- Move between days; future days are not allowed.
- Toggle: "Coach can read my journal".
- A daily prompt that rotates through 14 prompts.
- A free-text entry for the day.

---

## 11. Capture (brain dumps)

**Adding a capture**
- **Record** a voice brain dump: up to 90 minutes, transcribed automatically.
- **Add Notes (Wispr Flow, Others)…**: paste text or import a text file.

**List**
- All captures, with delete.
- Empty state: "Get it out of your head".

**Capture details**
- Editable title.
- **Transcribe**, if not transcribed yet.
- **Ask Follow-ups**: the AI asks clarifying questions, which are shown in a follow-ups section.
- **Extract Goals and Tasks**: the AI turns the text into goals and tasks.
- Editable text.

---

## 12. Daily Sync (planning sheet)

**Step 1**
- "Good {morning}. Do you need help planning today?"
- **Yes, help me plan** or **No, I've got a clear idea**.

**Step 2**
- While working: "Drafting your day…".
- Result: "Here's a plan for today".
  - A short summary.
  - A toggle between **Planned** and **All tasks**.
  - Each proposed block can be switched on or off. It shows its goal, time, length and why it was chosen.
  - Unscheduled tasks have **Plan It**.
- **Try Again**, **Add to Calendar**, and Back / Cancel.

---

## 13. Season Setup (multi-step)

1. **Length**
   - 12 weeks (recommended), 4 weeks, or a custom 2–26 weeks.
   - Optional season name.
2. **"Rank what matters this season"**
   - Edit the goals.
   - Set each goal's tier: Core / Secondary / Support.
   - Move goals up or down, and remove them.
   - Add a goal by typing it and pressing Return.
   - A warning when there are more than three Core goals.
3. **Coach questions**
   - While loading: "Your coach is reading your goals…".
   - Then multiple-choice questions, "Question X of N". The user can **Skip** or type their own answer.
4. **"Your season is ready"**
   - A summary.
   - **Start Season**.

---

## 14. Reflect (end-of-day sheet)

In the morning it reflects on yesterday; at other times, on today. A step indicator shows progress.

1. **Progress per goal**
   - For each Core and Secondary goal: "How much closer did today bring you to {goal}?"
   - Answers:
     - A massive amount
     - Solid progress
     - Mixed
     - Little progress
     - Not relevant
   - An optional note.
2. **Energy**
   - For each of the day's blocks: mark it done or not done.
   - Tag it as Energizing or Draining.
3. **"One question from your coach"**: answer by multiple choice or in your own words.
4. **Finish**: saves the reflection. If any blocks were missed, the coach posts a chat message offering to reschedule them.

---

## 15. Insights (Stats)

**Period**: Week, Month or Season.

**Summary numbers**
- Time focused, with a per-day figure.
- Tasks done, with how many are still open.
- Overdue tasks.
- Days with any focus time.

**"Each Day" chart**: hours per day, split by goal, with tasks completed per day.

**Classes & Projects progress**: tasks done, tasks open and hours, for each class or project.

**Goals**: hours vs. target, for each goal.

**Accountability**
- For each Core goal: hours spent, hours planned and pace over the season.
- A verdict, plus a "Fix:" line with one suggested correction.
- A warning when time is unbalanced across goals.

**Today's idea**: one productivity idea, rotating through 18.

**"Tasks from mail and meetings"**
- **Find** scans connected mail and meeting notes for tasks. It also runs automatically every 12 hours.
- Afterwards it shows "Added: …".

**Weekly Coaching**
- **Get This Week's Review**: the AI writes a weekly review.
- Then **Ask Again** or **Chat with Coach**.

---

## 16. Classes & Projects

**List**
- Filter field.
- **New Class** and **New Project**.
- Sections: Priority, Active and Done, each with a count.
- Empty section: "Nothing here yet."

**Each class or project**
- Icon and color.
  - Pick from 8 preset colors, a custom color, or a hex code.
  - Pick an icon from a searchable symbol library, or choose None.
- Name, which can be renamed inline.
- "Archived" marker.
- Number of open tasks.
- A Class / Project switch.
- A linked goal, or "No goal".
- Sub-projects (classes only).
  - Shown with their open-task counts.
  - Add a sub-project by name, or remove one. Removing it clears it from its tasks.
- More actions:
  - Move to Priority, or Remove from Priority
  - Mark Done, or Restore
  - Archive, or Unarchive
  - Delete

---

## 17. Settings

**Account**
- Avatar:
  - a photo from the library
  - a symbol icon
  - or initials (**Use Initials**)
  - plus a color from 8
- Signed-in account and a note about sync.

**Email preferences**, each a toggle:
- Tasks left undone.
- Weekly goal progress.
- Tips and check-ins.

**Connections**
- **Todoist**: connect with an API token. Once connected it shows its status and a **Disconnect** option. Labels can be synced too.
- **Google Calendar**: Sign in, **Sync Now** and **Disconnect**.
- **Meeting-notes services** (several providers): sign in, sync and disconnect for each.
- **Apple Calendar**: connect.
- **"Save time blocks to"**: pick the calendar that new blocks are written to.

**Planning system**
- Goals vs. Classes & Projects.
- Default grouping and sort for Tasks.
- Default block length: 15–240 minutes.
- Day start and day end.

**AI**
- "Instructions for the coach": free text.
- Provider:
  - **Bearing**: choose a fast, balanced or most-capable model.
  - **Another provider**: enter an API key and pick a model from the available list.
- **Test Connection**.
- **Go Through Onboarding Again**.
- **Start Fresh**: wipes all data, after a confirmation ("Forget and Start Over").

**Music Credits**.

---

## 18. Widgets

All widgets show live data from the app, refresh at the start and end of every block and at least every 15 minutes, and open the app when tapped.

| Size | What it shows |
|---|---|
| Small | Day score %. Then the NOW block (or the next block's time and title); or, if there are no blocks, "N due today". |
| Medium | Everything in Small, plus up to 3 tasks under "DUE TODAY". |
| Large | Everything in Medium, plus up to 4 later blocks under "LATER", each with its goal color. |
| Lock Screen circular | Day score as a gauge. |
| Lock Screen rectangular | A NOW / UP NEXT / TODAY label, a title, and a time range or due count. |
| Lock Screen inline | "Now: {title}", or "{time} {title}", or "X% of today done". |
| StandBy | The same content as the Home Screen widgets. |

---

## 19. Focus Live Activity

**Lock Screen**
- State: FOCUSING, BREAK or PAUSED.
- Session title.
- Large timer and a progress bar.
- "Round X of Y", in Pomodoro mode.
- The goal's color.

**Dynamic Island**
- Expanded: Focus or Break label, timer, title, progress and round.
- Compact: state icon and timer.
- Minimal: state icon only (focus, break or paused).

Tapping it opens the Focus screen.

---

## 20. Data the user works with (for reference)

- **Season**: name, start date, length in weeks, compass.
- **Goal**:
  - title, why, done-when, color
  - weekly hours target
  - notes
  - status, coach note
  - tier
  - archived flag
- **Task**:
  - title, notes
  - goal or class/project, sub-project
  - due date
  - priority P1–P4
  - done
  - resource links
  - labels
- **Class / Project**:
  - name, class-or-project
  - color, icon
  - linked goal
  - sub-projects
  - priority, done and archived flags
- **Time block**: title, start, end, linked goal or task, energy tag, done.
- **Focus session**: time focused, time paused, distractions, quality.
- **Journal entry**: per day.
- **Capture**: voice or notes, text, follow-ups.
- **Reflection**: per day.
- **Coach chat message**, including whether its proposed actions were applied.
- **Coach memory facts**.
- **Saved task views**.

---

## Deliverables

Design every screen, sheet, state and surface listed above for iPhone (closed), iPad, and iPhone Duo (open). Include:
- empty, loading, error and permission-denied states
- light and dark appearance
- the widgets, Lock Screen widgets, StandBy, Live Activity and Dynamic Island
