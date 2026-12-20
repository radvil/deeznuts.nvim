# Future Plan: Non-Blocking Keymap Proxy Daemon for Smooth `deeznuts.nvim` Animation

> **Status**: Proposed research & design plan (not yet implemented).

## 1. Problem Statement & Empirical Findings

While `deeznuts.nvim` renders smoothly during Normal, Insert, Visual (`v`), Operator-pending (`d`, `c`, `y`), Command-line (`:`), and Lua `vim.fn.getchar()` loops, it still **visually freezes** whenever Neovim waits mid-sequence inside its C `vgetorpeek` input loop—such as:

- Multi-key mapping prefixes: `<Space>` (`<leader>`), `]`, `[`, `g`, `z`, `<C-w>`
- Single-character motion/command waits: `f`, `F`, `t`, `T`, `r`, `m`, `'`

### What We Observed in `NVIM v0.12.6`

Using PTY timing tests with a `40ms` `uv.new_timer()` while holding `<Space>` (mapped to `<Space>a`) or `f` for `200ms` before `<Esc>`:

| State / Mode | `vim.fn.mode()` | `vim.fn.mode(1)` | `uv.new_timer()` raw callback | `vim.schedule()` callback |
| --- | --- | --- | --- | --- |
| Command-line (`:`) | `"c"` | `"c"` | Fires every 40ms | Fires every 40ms |
| Operator-pending (`d`) | `"n"` | `"no"` | Fires every 40ms | Fires every 40ms |
| Lua `vim.fn.getchar()` | `"n"` | `"n"` | Fires every 40ms | Fires every 40ms |
| Pending mapping (`<Space>`, `]`, `[`) | `"n"` | `"n"` | Fires every 40ms (`fast_event = true`) | **Blocked until `<Esc>` / `timeoutlen`** |
| Char wait (`f`) | `"n"` | `"n"` | Fires every 40ms (`fast_event = true`) | **Blocked until `<Esc>` / char** |

Additionally, calling Neovim UI/buffer APIs directly from the raw `uv.new_timer()` callback (`vim.in_fast_event() == true`) is forbidden by Neovim:

- `nvim_buf_set_lines` -> `E5560: nvim_buf_set_lines must not be called in a fast event context`
- `nvim__redraw` -> `E5560: nvim__redraw must not be called in a fast event context`
- `nvim_exec2` (`vim.cmd("redraw")`) -> `E5560: nvim_exec2 must not be called in a fast event context`

Because Neovim's C core holds `vim.schedule` while `typebuf` contains an unresolved prefix, any pure-Lua background timer inside Neovim cannot update the donut window until the key sequence finishes or times out.

---

## 2. Goal & Non-Goals

### Goals
1. **Zero animation pause** when pressing leader/prefix keys (`<Space>`, `]`, `[`, `g`, `z`) or single-char waits (`f`, `F`, `t`, `T`, `r`).
2. **Preserve 100% native Neovim semantics**:
   - Buffer-local & filetype-specific keymaps (e.g., LSP mappings, `]b`, `[d`)
   - Operator counts (`3]b`, `2dw`)
   - Dot-repeat (`.`) and macro recording (`q`)
   - Normal typing in Insert, Replace, Command-line, and Terminal modes
3. **Zero root privileges** and **terminal-agnostic** behavior (works over SSH, inside `tmux`, Kitty, Alacritty, WezTerm, etc.).

### Non-Goals
- Replacing Neovim's keymap configuration syntax (all existing `vim.keymap.set` mappings should remain defined in Neovim).
- Bypassing Neovim's security or fast-event invariants.

---

## 3. Approach Comparison

| Approach | Keeps `deeznuts.nvim` spinning during `<Space>`/`]`/`[`? | Knows Neovim mode & buffer keymaps? | Preserves `.` repeat, counts, macros natively? | Portability / Complexity |
| --- | --- | --- | --- | --- |
| **OS-level daemon** (`/dev/input`, `evdev`, `keyd`) | Yes | No (needs separate IPC, blind to terminal focus) | Partially | Linux-only, needs elevated permissions |
| **Terminal-specific key tables** (Kitty / WezTerm / tmux) | Yes | No (hard to sync Insert vs Normal & buffer maps) | Partially | Locked to one terminal/multiplexer |
| **In-Neovim `vim.fn.getchar()` dispatcher** | Yes (observed in PTY test) | Yes (full access to Lua state) | Edge cases with counts, `.` repeat, and macros | Pure Lua, but re-implements `typebuf` dispatch |
| **PTY Proxy Wrapper + Mode Sync (Recommended)** | **Yes** | **Yes** (synced via Unix socket from Neovim) | **Yes** (flushes complete raw sequence in one `write()`) | Cross-terminal, user-space, clean separation |

### Why the PTY Proxy Wins
When the proxy holds `" "` (waiting for `"f"`, `"f"`) and then writes `" ff"` into Neovim's PTY master file descriptor in **one atomic `write()`**, Neovim reads all 3 bytes into `typebuf` immediately. `vgetorpeek()` resolves `<Space>ff` in `0ms` without ever entering a timeout wait, and Neovim executes the mapping natively with full support for counts, `.` repeat, and macros.

---

## 4. System Architecture

```mermaid
flowchart LR
    User["Terminal stdin / stdout"] <-->|"Raw bytes + SIGWINCH"| Proxy["PTY Keymap Proxy (Rust / Go / Python)"]
    Proxy <-->|"PTY master/slave FD"| Nvim["Neovim Process"]
    Nvim -->|"Unix socket / pipe: mode + keymap trie"| Proxy
```

### Interaction Sequence (`<Space>ff` Example)

```mermaid
sequenceDiagram
    participant T as Terminal
    participant P as PTY Proxy
    participant N as Neovim + deeznuts.nvim

    N->>P: Sync { mode="n", prefixes={" ", "]", "["}, maps={...} }
    Note over N: Donut spinning at 24fps in idle Normal mode
    T->>P: Press <Space>
    Note over P: Matches prefix " " in Trie -> BUFFERING (do NOT forward)
    Note over N: Neovim receives nothing -> Donut keeps spinning smoothly!
    T->>P: Press f
    Note over P: " f" still ambiguous prefix (" ff", " fg") -> keep BUFFERING
    T->>P: Press f
    Note over P: Exact leaf match " ff" -> flush all bytes at once!
    P->>N: write(" ff") to PTY
    N->>N: Executes <Space>ff immediately (0ms vgetorpeek wait)
```

---

## 5. Detailed Component Design

### 5.1 PTY Proxy Core

- **Runtime choice**:
  - **Rust** (`nix` / `portable-pty` / `tokio`) or **Go** (`creack/pty`): best for sub-millisecond input latency, clean single-binary distribution (`donut-proxy nvim`), and zero GC pauses.
  - **Python** (`pty`, `termios`, `selectors`): fastest for an initial weekend prototype.
- **Terminal setup**:
  - Put host `stdin` into raw mode (`termios` `cfmakeraw`), restoring original `termios` cleanly on exit/panic/`SIGTERM`.
  - Forward terminal window dimensions (`TIOCGWINSZ` / `TIOCSWINSZ`) on startup and on every `SIGWINCH`.
- **Event loop**:
  - Multiplex three file descriptors:
    1. Host `stdin` (user keystrokes)
    2. `nvim` PTY master FD (screen output from Neovim -> host `stdout`)
    3. Control Unix domain socket (mode/keymap updates from Neovim)
    4. Timer deadline (for `<Esc>` disambiguation & optional mapping `timeoutlen`)

### 5.2 Terminal Input Tokenizer (Byte Stream -> Key Tokens)

Raw terminal `stdin` is a byte stream, not discrete key events. Splitting a multi-byte escape sequence mid-flight breaks keys, so the proxy must tokenize incoming bytes first:

- **ASCII printable & control bytes**: single byte (`0x20` = `<Space>`, `0x0d` = `<CR>`, `0x01`..`0x1a` = `<C-a>`..`<C-z>`).
- **UTF-8 multibyte characters**: inspect leading byte (`0xC0..0xDF` = 2 bytes, `0xE0..0xEF` = 3 bytes, `0xF0..0xF7` = 4 bytes) and treat the full codepoint as one token.
- **Escape sequences (`0x1b`)**:
  - Distinguish standalone `<Esc>` vs `Alt+<key>` (`\x1b` + char) vs CSI (`\x1b[...`) / SS3 (`\x1bO...`) sequences using a short `ttimeoutlen` (e.g. `10–50ms`) when `0x1b` arrives alone.
  - **CSI / Kitty Keyboard Protocol**:
    - Legacy CSI: `\x1b[` followed by parameter bytes (`0x30..0x3f`), intermediate bytes (`0x20..0x2f`), and final byte (`0x40..0x7e`).
    - Kitty protocol (`\x1b[<codepoint>;<modifiers>u`) and `modifyOtherKeys` (`\x1b[27;<mod>;<code>~`): recognize and normalize into canonical key tokens if your terminal sends them (Neovim 0.10+ enables Kitty protocol automatically on supporting terminals).
- **Mouse / focus / bracketed paste events**:
  - `\x1b[<...M` / `\x1b[<...m` (SGR mouse), `\x1b[I` / `\x1b[O` (focus gained/lost), `\x1b[200~ ... \x1b[201~` (bracketed paste) must **always bypass** the combo buffer immediately!

### 5.3 Trie-Based Keymap Matcher & Buffering State Machine

Build a prefix Trie per mode from Neovim's active keymaps.

#### States
1. **`PASSTHROUGH`** (active when mode is `i`, `R`, `c`, `t`, or `donut_active == false` if scoped to donut):
   - Forward every token straight to the PTY master FD.
2. **`IDLE`** (in `n`, `v`, `V`, `\22`, `s`, `no`):
   - If token is a count digit (`1`–`9`) -> transition to `COUNT_ACCUM` (hold digit or forward? Note: holding count digits too avoids partial `3]b` hangs if user pauses between `3` and `]`!).
   - Wait: holding `1`–`9` in `COUNT_ACCUM` (with an option to pass through after `timeoutlen` or non-prefix) also keeps `3<Space>a` smooth! Alternatively, only hold once a prefix token arrives (`3` passes to Neovim normally? Wait: test whether `3` alone in Normal mode blocks `vim.schedule` — remember in Neovim `3` waits in `normal_cmd`/`vgetc`, so buffering counts too is worth testing!).
   - If token matches a Trie root (e.g. `<Space>`, `]`, `[`, `g`, `z`) or a single-char motion prefix (`f`, `F`, `t`, `T`, `r`, `m`, `'`, `` ` ``, `"`, `q`, `@`) -> transition to `BUFFERING`.
   - Otherwise -> flush immediately to PTY.
3. **`BUFFERING`**:
   - Append incoming raw bytes to `buf` and step down the Trie:
     - **Exact leaf with no children**: flush `buf` in a single `write()`, return to `IDLE`.
     - **Exact leaf WITH children** (ambiguous mapping, e.g., `<Space>f` AND `<Space>ff` both exist): wait up to `timeoutlen`; if next token continues a child, keep buffering; if `timeoutlen` expires or next token doesn't match any child, flush `buf` (or replay longest prefix + remaining token).
     - **Internal node (prefix only)**: keep buffering until leaf match, `<Esc>` cancel (discard `buf` or forward `<Esc>` depending on mode), or mismatch (flush `buf` as-is so normal fallback works).
     - **Single-char wait mode** (`f`, `F`, `t`, `T`, `r`, `m`, `'`, `` ` ``, `"`, `q`, `@`): wait for exactly 1 next key token (unless `<Esc>` cancels), then flush `buf` in one `write()`.

### 5.4 Neovim Control Bridge (Lua Side)

Neovim pushes state to the proxy over a Unix domain socket (`vim.uv.new_pipe(false)`):

1. Proxy creates a temporary Unix socket path (e.g. `$XDG_RUNTIME_DIR/donut-keymap-<pid>.sock`) and passes it via env var `DONUT_KEYMAP_SOCK=...` when spawning `nvim`.
2. A lightweight Neovim plugin module connects to `DONUT_KEYMAP_SOCK` on startup (`VimEnter`).
3. On `ModeChanged`, `BufEnter`, `LspAttach`, and `deeznuts.start()` / `deeznuts.stop()`:
   - Collect active mode via `vim.fn.mode(1)`.
   - Collect mappings via `vim.api.nvim_get_keymap(mode)` and `vim.api.nvim_buf_get_keymap(0, mode)` (extracting `lhsraw` / `lhs` bytes!).
   - Send compact newline-delimited JSON (or MsgPack via `vim.mpack.encode`):
     ```json
     {
       "mode": "n",
       "timeoutlen": 1000,
       "ttimeoutlen": 50,
       "donut_active": true,
       "maps": [" ", "]b", "[b", " ff", " fg", "gg"]
     }
     ```
   - Note: Using `lhsraw` (raw byte string from `nvim_get_keymap`) ensures `<Leader>`, `<Space>`, `<C-...>`, and special keys match the terminal's byte representation directly!

### 5.5 Optional Live Combo Indicator (Research Topic)

Because Neovim has not received the buffered keys yet, Neovim's built-in `showcmd` won't display `<Space>f` while buffered in the proxy. Options to research:

- **Option A**: Proxy writes a small status string to a shared file / Unix socket? Wait—if Neovim updates UI via `rpcnotify` / `vim.schedule`, remember `vim.schedule` DOES work when Neovim is idle in `Normal` mode! So the proxy **can** send `{"pending": "<Space>f"}` over RPC (`nvim_exec_lua`) to Neovim while buffering, and Neovim can show it in statusline/winbar/lualine or a tiny floating corner badge **without blocking `vgetorpeek`!**
- **Option B**: Proxy renders a lightweight status overlay via `which-key`-style floating window triggered from RPC while Neovim stays in idle `Normal` mode!

---

## 6. Alternative to Benchmark First: In-Neovim `vim.fn.getchar()` Proxy

Before building a full external PTY proxy, it may be worth prototyping a minimal in-Neovim experiment for comparison:

- Hook `<Space>`, `]`, `[` in Normal mode to a Lua function that loops on `vim.fn.getchar()` (since our PTY tests showed `vim.schedule` keeps firing every `40ms` inside `vim.fn.getchar()`).
- Once the combo matches a known mapping from `nvim_get_keymap("n")` / `nvim_buf_get_keymap(0, "n")`, invoke its `callback` or feed the `rhs` via `vim.api.nvim_feedkeys`.
- Compare how `.` repeat, counts (`3]b`), operator-pending (`d]b`), and macros (`q`) behave vs. the PTY proxy.

---

## 7. What Can Be Achieved (Beyond `deeznuts.nvim`)

Once a PTY proxy + Neovim mode/buffer sync sits between the terminal and Neovim, it acts as a **mode-aware programmable keyboard controller** at the terminal boundary, unlocking several capabilities beyond smooth animations:

1. **Mode-Aware Home-Row Mods, Tap-Hold, & Chording (No Firmware Needed)**
   - Simultaneous chords (e.g., `j`+`k` within `35ms` -> `<Esc>`) or tap-hold (`<Space>` = space on tap, `<Leader>` on hold) on any stock keyboard without QMK/ZMK firmware or root-level `evdev`/`kanata` permissions.
   - Because the proxy knows Neovim's active mode, chords and tap-hold rules can apply *only* in Insert mode or *only* in Normal mode without interfering with normal typing elsewhere.
2. **True Non-Blocking Keymap HUD / `which-key` Replacement**
   - Holding partial sequences in the proxy while Neovim stays idle in Normal mode lets the proxy push pending prefixes and countdown progress over RPC—enabling animated or live-filtered keymap hints without `vgetorpeek` freezing Neovim.
3. **Mode-Aware Input Analytics & Ergonomics Telemetry**
   - Measure true inter-key latency (`ms` between `<Space>` and `f`), chord frequency, Insert-mode WPM vs. Normal-mode navigation efficiency, and slow/unused mappings using exact PTY arrival timestamps before Neovim consumes `typebuf`.
4. **Built-In Key-Caster & Deterministic Session Replay**
   - **Screencast key-caster**: render formatted sequences (`<Space>ff`, `3dd`, `<C-w>v`) on a statusline/floating badge synced with Neovim modes.
   - **Deterministic replay**: log `(timestamp, raw_bytes)` at the PTY boundary to deterministically reproduce tricky bugs, macro races, or tutorials.
5. **App-Level Panic / Unfreeze & Safety Guardrails**
   - Intercept a dedicated emergency hotkey in the proxy (independently of Neovim's main thread) to interrupt runaway Lua loops (`SIGUSR1`/cancel) or safely recover a hung session.
   - Optional guardrails for destructive sequences (e.g., intercepting `ZQ` on modified buffers or requiring double-tap confirmation).
6. **Async-Friendly Multi-Nvim Routing & Sidecar Integration**
   - Route one keyboard session across multiple embedded/split `nvim` instances, or share keybindings with an external sidecar (LSP cache, AI agent, build watcher) without competing for Neovim's `vgetorpeek` input loop.
7. **Instant Local Feedback Over High-Latency SSH**
   - When wrapping an SSH-hosted Neovim session, buffer prefixes and render combo feedback locally with zero round-trip lag, then transmit the resolved sequence in a single packet.

---

## 8. Implementation Roadmap

- **Phase 1 — Minimal PTY Passthrough**:
  - Spawn `nvim` inside a PTY (`termios` raw mode, `SIGWINCH` forwarding, bidirectional byte copy).
  - Verify `deeznuts.nvim` (`:Deeznuts background_mode`) renders identically inside the proxy.
- **Phase 2 — Input Tokenizer**:
  - Handle UTF-8, CSI, SS3, Kitty keyboard protocol (`\x1b[...u`), SGR mouse, bracketed paste, and `<Esc>` `ttimeoutlen`.
- **Phase 3 — Neovim Socket Sync**:
  - Pass `DONUT_KEYMAP_SOCK` env var to `nvim`.
  - Push `ModeChanged` + `BufEnter` + `lhsraw` keymap lists from Neovim Lua to the proxy.
- **Phase 4 — Trie Buffering & Atomic Flush**:
  - Implement `PASSTHROUGH` / `IDLE` / `COUNT_ACCUM` / `BUFFERING` state machine + single-char wait prefixes (`f`/`t`/`r`).
  - Verify `deeznuts.nvim` keeps spinning smoothly while holding `<Space>`, `]`, `[`, `f`.
- **Phase 5 — Edge Cases & UX Polish**:
  - Optional pending-key indicator / key-caster pushed back to Neovim statusline/float via RPC.
  - Test inside `tmux`, over SSH, with `which-key.nvim`, macros, counts, and `.` dot-repeat.
- **Phase 6 — Extended Capabilities (From Section 7)**:
  - Add configurable mode-aware chords / tap-hold rules (`j`+`k` -> `<Esc>`, tap-hold `<Space>`).
  - Add PTY keystroke timing telemetry / replay logger and emergency unfreeze hotkey.
  - Explore non-blocking keymap HUD and SSH local-echo mode.

---

## 9. Open Research Questions

1. **Does `COUNT_ACCUM` need buffering too?** Check with a PTY timing test whether pressing `3` in Normal mode (before `j` or `]b`) blocks `vim.schedule` in `NVIM v0.12.6`, or only prefix mappings do.
2. **Kitty Keyboard Protocol vs Legacy VT**: How does `nvim_get_keymap`'s `lhsraw` encode `<C-Space>` or `<M-a>` compared to Kitty's `\x1b[...u` sequence?
3. **Macros (`q`) & `feedkeys` vs PTY write**: When the proxy flushes `" ff"` in one `write()` during macro recording (`qa...q`), confirm Neovim records the resolved sequence cleanly.
4. **Control Channel Choice**: Compare using Neovim's built-in `--listen` / `vim.v.servername` RPC vs. a dedicated `vim.uv.new_pipe` Unix socket owned by the proxy.
5. **Rapid Mode Transitions**: What happens if a mapping switches from Normal -> Insert (`<Space>i` or `ciw`) while another key is already typed right after it? (Atomic flush of a complete combo ensures Neovim processes the mode transition before subsequent keys.)
