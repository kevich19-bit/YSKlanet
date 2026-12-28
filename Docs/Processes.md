# Local sources · YSKlanet 7

For a quick check, choose **Task center → Sources → Choose file…** and watch a file grow. Project deadlines and timers require no Terminal setup. An exact unit count needs a report from the tool doing the work.

## Try it without an AI account

Open Terminal in a trusted source folder. Use Python 3.9 or later and a dedicated local folder excluded from cloud sync. The default is `~/YSK Activity`.

```sh
python3 -I -B Tools/activity.py init
```

In **Task center → Sources** choose the **YSK Activity** folder inside your home directory and enable **Rendering**. Each source is off by default. Keep the scope to this one subfolder.

```sh
python3 -I -B Tools/activity.py emit render demo running --units 12 80
```

You should see 15%. Reuse the same ID to update this row. Finish the trial with the commands below.

```sh
python3 -I -B Tools/activity.py emit render demo review --units 80 80
python3 -I -B Tools/activity.py emit render demo complete
python3 -I -B Tools/activity.py clear render demo
```

Even a full frame count stays in review until you report `complete`. Use `clear` to remove this entry from the status file. Your actual output stays in place.

### Already using YSK Status

YSKlanet links one folder at a time. You may reuse a private status folder you own. In **every** command, including hook definitions, put `--folder "$HOME/YSK Status"` before `init`, `emit`, `hook`, `frames` or `clear`. Use the correct absolute folder path. Running `init` preserves an existing `status.json`. A valid file is required. Linking a new folder resets the extra source selection.

## Generation, builds and rendering

```sh
python3 -I -B Tools/activity.py emit generation test running --units 2 6
python3 -I -B Tools/activity.py emit build build1 queued
python3 -I -B Tools/activity.py emit build build1 running
python3 -I -B Tools/activity.py emit build build1 complete
python3 -I -B Tools/activity.py clear generation test
python3 -I -B Tools/activity.py clear build build1
```

You can set a short label with `--label "Cut"`. Labels are plain text, up to 48 characters. Keep client names, secrets, file paths and prompts out of them. Use a neutral ID such as `cut-3`. IDs may use ASCII letters, digits, dot, hyphen, colon and underscore. Only a truncated digest is saved. Predictable IDs can still be recognizable.

Only use `--units done total` with a known total. Without counts the app shows the state alone. Pick `queued`, `running`, `waiting`, `review`, `blocked`, `deferred`, `failed`, `cancelled` or `complete` as appropriate. Confirm completion only after checking the result.

### FFmpeg

Send only FFmpeg progress to `frames`. To test without a video or output file use this short text stream.

```sh
printf 'frame=12\nframe=80\nprogress=end\n' | python3 -I -B Tools/activity.py frames clip --total 80
python3 -I -B Tools/activity.py clear render clip
```

In your own workflow route `-progress pipe:1` to the same reader only when stdout is free. Keep video data on a separate output. Check the FFmpeg exit status and output file separately. If saving the status fails, the reader drains the progress stream. If it ends early, check the actual frame count.

## Optional Codex and Claude Code hooks

Enable the matching source in the app, then try a synthetic event. For Claude Code, replace `codex` with `claude` in both commands.

```sh
printf '%s' '{"session_id":"trial","hook_event_name":"Stop"}' | python3 -I -B Tools/activity.py hook codex
python3 -I -B Tools/activity.py clear codex trial
```

The examples assume your reviewed script is at `~/YSKlanet/Tools/activity.py` and `/usr/bin/python3` is version 3.9 or later. Adjust both paths if needed. Back up your settings and merge only the entries you need into existing arrays. Duplicate hooks can run more than once. Keep the script private and protected from changes by others.

The original hook may send private messages, paths and command arguments to stdin. This adapter discards those fields and never returns tool decisions or launches agents. Review [the script](../Tools/activity.py) before enabling it.

### Codex

For supported Codex versions use `$CODEX_HOME/hooks.json` or `~/.codex/hooks.json`. Review the source and exact changes in the CLI with `/hooks`. Trust only reviewed commands. Organization policies may restrict hooks. See [OpenAI documentation](https://developers.openai.com/codex/hooks/).

```json
{
  "hooks": {
    "UserPromptSubmit": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook codex"
    }]}],
    "PermissionRequest": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook codex"
    }]}],
    "Stop": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook codex"
    }]}]
  }
}
```

### Claude Code

Use `~/.claude/settings.json` for personal settings in local Claude Code. Check your version and review the active hooks against [Anthropic documentation](https://code.claude.com/docs/en/hooks).

```json
{
  "hooks": {
    "UserPromptSubmit": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook claude"
    }]}],
    "PermissionRequest": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook claude"
    }]}],
    "Stop": [{"hooks": [{
      "type": "command", "timeout": 4,
      "command": "/usr/bin/python3 -I -B \"$HOME/YSKlanet/Tools/activity.py\" hook claude"
    }]}]
  }
}
```

A prompt sets Running, a permission request sets Waiting and a turn ending sets In review. An optional `PostToolUse` handler can refresh after tools run, but may be frequent and receive large payloads. The adapter skips unsupported inputs and events over 256 KiB. Missing updates do not imply a failed task. Client integration was tested with synthetic events.

## Retention and disconnection

The folder must have mode `0700` and the status files `0600`. The adapter keeps up to 64 records from the last 24 hours in `activity.json`. Timestamps use Unix milliseconds. Expired entries leave the file at the next successful write. The file may stay on disk longer without writes. A running job with no update for an hour is marked stale. Other processes with folder access can supply inaccurate events.

1. Disable the specific hooks you added in the producer and stop sending events.
2. Switch off a source or choose **Unlink folder** to revoke access for the app.
3. To remove **all** entries for one source use, for example, `python3 -I -B Tools/activity.py clear render`. Append an ID to clear just that entry. Clearing is irreversible. It leaves `status.json` and `codex.json` alone.

[Quick start](English.md) · [Русский](Processes.ru.md)
