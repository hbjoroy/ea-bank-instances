"""Prepare just the shared files for review on one of the two BRG bank branches."""
import argparse
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "templates" / "bank-bruk"
ROLES = {"minoa-bank": "bics_mino", "isdalen": "bics_isda"}


def stage(bank: str, destination: Path) -> None:
    role = ROLES[bank]
    destination.mkdir(parents=True, exist_ok=False)
    for folder in ["templates", "migrations/agent"]:
        target = destination / folder
        target.mkdir(parents=True)
        for source in sorted((SOURCE / folder).iterdir()):
            if source.suffix not in {".yaml", ".sql", ".in"}:
                continue
            data = source.read_text(encoding="utf-8")
            if source.suffix == ".in":
                if "__BICS_WORKER_ROLE__" not in data:
                    raise ValueError("Missing BICS role placeholder")
                data = data.replace("__BICS_WORKER_ROLE__", role)
            path = target / source.name.removesuffix(".in")
            with path.open("x", encoding="utf-8", newline="\n") as out:
                out.write(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bank", choices=ROLES)
    parser.add_argument("destination", type=Path, help="New review directory outside the bank checkout")
    args = parser.parse_args()
    stage(args.bank, args.destination)
