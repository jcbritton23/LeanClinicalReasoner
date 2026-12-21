# Connecting a host application

Read [INTEGRATION.md](INTEGRATION.md) first. Use a backend process on the same machine. Keep the service on loopback and the bearer token out of prompts, browser code, logs and version control. Use fictional data only.

1. Check whether `models/r10/r10MbVA.pt` is installed:
   - **If present (R10 free-text mode):** Ensure `.venv` has `api/requirements-r10.txt` installed, run `./api/start.sh --r10`, run `LCR_TOKEN="$(cat private/api.token)" python3 api/smoke.py`, and confirm `mode == "r10"`.
   - **If not present:** Either install a verified R10 release bundle via `python3 api/install_r10.py --url <RELEASE_URL> --sha256 <SHA256>` (or `--from-file <LOCAL_TARBALL>`), or start `./api/start.sh` in `structured` mode and confirm `mode == "structured"`. See [docs/R10_INVENTORY_AND_PROVENANCE.md](docs/R10_INVENTORY_AND_PROVENANCE.md) for current R10 bundle availability.
2. Identify the host's conversation ID, message/event source, generation call, and delivered-reply hook. In `r10` mode, send ordinary text (`user_message` to `/v1/reason`, delivered `assistant_message` to `/v1/reply`). In `structured` mode, if there is no structured translator, report that gap. Never silently substitute a new extractor for R10 or treat missing input as a denial.
3. Implement the session and revision protocol. Add tests for duplicate deliveries, two independent chats, restart, and unavailable service. Preserve the host's independent safeguards.
4. Inject only `directive_text` for the current reply if present. Keep it separate from user content. Record only what was actually delivered. Close completed sessions.
5. Report which translator, binary, bundle hash, and mode ran. Never claim clinical validation or full study reproduction. Do not modify the Lean rules for an integration.
