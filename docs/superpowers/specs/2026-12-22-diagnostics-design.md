# Local diagnostics

**Why:** when something goes wrong in Quill, there should be enough on disk to work out what happened. Before this, the log was erased at each launch and most failures were silent.

**Limits:** nothing leaves the Mac. The text being checked, suggestions, rewrites and window titles are never recorded. App names are. Apps where Quill is turned off are not mentioned.

## Approaches

- **Local files plus an export (chosen).** No dependency, and the README's "no server" stays true. Problems are only visible on a Mac you can reach, which is fine: Quill runs on one.
- **Sentry, opt-in.** Reports from other people's Macs, at the cost of a dependency and that promise.
- **Apple's unified log only.** An app cannot read its own earlier sessions back, so it cannot be exported.

## Design

- `DiagnosticLog` (QuillCore) appends to one file a day in `~/Library/Logs/Quill/`, from any thread. It writes at once, so the last lines before a crash survive. Files are kept 7 days, and a day is capped at two files of 5 MB.
- Repeating problems (field reads, underline positions) are logged at most once every 10 minutes for each app and reason.
- `ErrorSummary` reduces an error to its domain, code and case name. Error descriptions are never logged: the model's can contain the prompt.
- `CrashReports` finds macOS crash reports for Quill's bundle ID. Each is logged once, at launch or a minute later, since macOS may write it late.
- "Export Diagnostics…" saves a zip of the logs, the crash reports and a summary. Dictionary and dismissed suggestions appear as counts. The history database is left out, because it holds text.
