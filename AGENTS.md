# Connecting a host application

Read [INTEGRATION.md](INTEGRATION.md) first. Use a backend process on the same machine. Keep the service on loopback and the bearer token out of prompts, browser code, logs and version control. Use fictional data only.

1. Choose the operating mode:
   - **R11g free-text mode (recommended for ordinary chat text):** If `models/r11g/r11g_up_selblend.pt` is missing, run `python3 -m venv .venv && .venv/bin/pip install -r api/requirements-r10.txt && .venv/bin/python api/install_r11g.py`. Then start `./api/start.sh --r11g`, run `LCR_TOKEN="$(cat private/api.token)" python3 api/smoke.py`, and confirm `mode == "r11g"`. Runs 100% locally and offline after installation with no paid API key.
   - **Structured mode (no ML dependencies):** Run `./api/start.sh`, run `api/smoke.py`, and confirm `mode == "structured"`.
2. Identify the host's conversation ID, message/event source, generation call, and delivered-reply hook. In `r11g` mode, send ordinary text (`user_message` to `/v1/reason`, actual delivered `assistant_message` to `/v1/reply`). In `structured` mode, if there is no structured translator, report that gap. Never silently substitute a new extractor for R11g or treat missing input as a denial.
3. Implement the session and revision protocol. Add tests for duplicate deliveries, two independent chats, restart, and unavailable service. Preserve the host's independent safeguards.
4. Inject only `directive_text` for the current reply if present. Keep it separate from user content. Record only what was actually delivered. Close completed sessions.
5. Report which translator (`r11g_up_selblend.pt` or structured), binary, bundle hash, and mode ran. Never claim clinical validation or identical end-to-end VERA-MH scores for `R11g` without re-evaluation. Do not modify the Lean rules for an integration.
