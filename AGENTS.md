# Connecting a host application

Read [INTEGRATION.md](INTEGRATION.md) first. Use a backend process on the same machine. Keep the service on loopback and the bearer token out of prompts, browser code, logs and version control. Use fictional data only.

1. Run ./api/start.sh and the smoke test. Confirm the returned mode.
2. Identify the host's conversation ID, structured event source, generation call and delivered-reply hook. If there is no translator, report that gap. Never silently substitute a new extractor for R10 or treat missing input as a denial.
3. Implement the session and revision protocol. Add tests for duplicate deliveries, two independent chats, restart and unavailable service. Preserve the host's independent safeguards.
4. Inject only directive_text for the current reply if present. Keep it separate from user content. Record only what was actually delivered. Close completed sessions.
5. Report which translator, binary and mode ran. Never claim clinical validation or full study reproduction. Do not modify the Lean rules for an integration.
