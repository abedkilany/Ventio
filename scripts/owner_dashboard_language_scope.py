"""Keep the English product gate separate from the owner-only Arabic dashboard."""
from pathlib import Path

OWNER_DASHBOARD_DATA = "tools/progress/progress-data.json"


def is_owner_dashboard_data(path: Path, root: Path) -> bool:
    """Only the exact dashboard source is exempt from the script-language scan."""
    return path.relative_to(root).as_posix() == OWNER_DASHBOARD_DATA
