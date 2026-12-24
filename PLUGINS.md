# Plugins

Views › Plugins has a small library, and you can add your own: paste its code or choose a `.js` file. Plugins run in every Bearing app (Mac, iPhone, web, Windows, Linux and Android), and sync with your account.

```js
/* bearing-plugin {"id":"open-count","name":"Open tasks","about":"Counts what is left","access":["tasks"]} */
const draw = () => { bearing.root.textContent = bearing.data.tasks.filter(t => !t.done).length + ' to go' }
draw(); bearing.onChange(draw)
```

The first line is required. `access` lists what the plugin needs, and is shown before you add it:

| Access | Gives |
| --- | --- |
| `tasks` | `bearing.data.tasks`, `bearing.data.areas` |
| `schedule` | `bearing.data.blocks` |
| `focus` | `bearing.data.sessions` |
| `write` | `addTask({ title, due })` (or a list), `completeTask(id)`, `addBlock({ title, start, minutes })` |

Every plugin also has `bearing.root` (its element), `store` and `save(value)` (up to 20 KB that syncs), `toast(text)` and `onChange(fn)`. The calls that change something return promises.

A plugin runs in a sandboxed frame: it can't reach your sign-in key, the rest of the page or the internet. Still, only add code you trust. Code can be up to 50 KB.
