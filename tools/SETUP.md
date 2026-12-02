Recreate by adding the below folders to rebuild the dashboard.

- `tools/metabase/metabase.jar`: download Metabase (open source) from https://www.metabase.com/start/oss/ and put the jar here, then run `dashboard/start_metabase.sh`.
  `tools/metabase/admin_credentials.txt` is created locally and is never committed.
- `tools/docxenv/`: Python virtual environment used by `tools/build_report.py`:
  `python3 -m venv tools/docxenv && tools/docxenv/bin/pip install python-docx` (plus any other imports at the top of `build_report.py`).

The SQL scripts, data, diagrams, figures, screenshots and the finished report (`report/`) are all included.
