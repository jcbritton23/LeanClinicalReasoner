"""Install the pinned v0.3.0 R11g research bundle, optionally from a local file."""
import argparse
import shutil
import tempfile
import urllib.request
from pathlib import Path

from install_r10 import REQUIRED_FILES, ROOT, safe_extract, sha256_file

URL = "https://github.com/jcbritton23/LeanClinicalReasoner/releases/download/v0.3.0/r11g-v0.3.0.tar.gz"
DIGEST = "d0d25aa17d72ef0469ad1c70a895fbf87d2790f0da554068f8a7221267241049"
DEST = ROOT / "models/r11g"


def install(local=None):
    DEST.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DEST.parent) as tmp:
        stage = Path(tmp)
        archive = local or stage / "bundle.tar.gz"
        if not local:
            with urllib.request.urlopen(URL, timeout=120) as source, archive.open("wb") as target:
                shutil.copyfileobj(source, target, 1 << 20)
        if sha256_file(archive) != DIGEST:
            raise ValueError("R11g archive checksum mismatch")
        folder = safe_extract(archive, stage / "unpacked")
        checked = {"SHA256SUMS.txt"}
        for line in (folder / "SHA256SUMS.txt").read_text().splitlines():
            digest, name = line.split()
            if sha256_file(folder / name) != digest:
                raise ValueError(f"Checksum mismatch for {name}")
            checked.add(name)
        if set(REQUIRED_FILES + ["r11g_up_selblend.pt", "drG1.pt"]) - checked:
            raise ValueError("Incomplete R11g bundle")
        if DEST.exists():
            if (DEST / "SHA256SUMS.txt").read_bytes() != (folder / "SHA256SUMS.txt").read_bytes():
                raise FileExistsError("Move the existing models/r11g directory before replacing it")
            for name in checked:
                if sha256_file(DEST / name) != sha256_file(folder / name):
                    raise ValueError(f"Existing {name} differs. Move models/r11g aside before reinstalling")
        else:
            folder.rename(DEST)
    print(f"R11g verified at {DEST}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-file", type=Path)
    install(parser.parse_args().from_file)
