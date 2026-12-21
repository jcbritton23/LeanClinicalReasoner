"""Install and verify the self-hosted R10-Open release bundle into models/r10/.

Usage:
  # Default: download and verify the pinned R10-Open release bundle (v0.2.0)
  python3 api/install_r10.py

  # Custom release URL + SHA-256
  python3 api/install_r10.py --url https://github.com/jcbritton23/LeanClinicalReasoner/releases/download/v0.2.0/r10-open-bundle-v0.2.0.tar.gz --sha256 <SHA256>

  # Or install from a locally staged tarball
  python3 api/install_r10.py --from-file dist/r10-open-bundle-v0.2.0.tar.gz
"""
import argparse
import hashlib
import shutil
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DEST = ROOT / "models" / "r10"
DEFAULT_RELEASE_TAG = "v0.2.0"
DEFAULT_URL = (
    f"https://github.com/jcbritton23/LeanClinicalReasoner/releases/download/"
    f"{DEFAULT_RELEASE_TAG}/r10-open-bundle-{DEFAULT_RELEASE_TAG}.tar.gz"
)
DEFAULT_SHA256 = "79baa6359960786ed42d6c763780eb21d8c2bc127992266673f4713922d2462b"

REQUIRED_FILES = [
    "distil.pt",
    "mini.pt",
    "denial.pt",
    "intent.pt",
    "behavior.pt",
    "follow_reader.pt",
    "distil_config/config.json",
    "distil_config/tokenizer.json",
    "distil_config/tokenizer_config.json",
    "mini_config/config.json",
    "mini_config/special_tokens_map.json",
    "mini_config/tokenizer.json",
    "mini_config/tokenizer_config.json",
    "mini_config/vocab.txt",
    "SHA256SUMS.txt",
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_dir(dest: Path) -> int:
    sums_file = dest / "SHA256SUMS.txt"
    if not sums_file.is_file():
        raise FileNotFoundError(f"Bundle is missing SHA256SUMS.txt in {dest}")
    if not ((dest / "r10_open.pt").is_file() or (dest / "r10MbVA.pt").is_file()):
        raise FileNotFoundError("Bundle is missing r10_open.pt (or r10MbVA.pt)")
    for rel in REQUIRED_FILES:
        if not (dest / rel).is_file():
            raise FileNotFoundError(f"Bundle is missing required file: {rel}")
    checked = 0
    for line in sums_file.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        expected, rel = s.split(None, 1)
        rel = rel.lstrip("*")
        target = dest / rel
        if not target.is_file():
            raise FileNotFoundError(f"Checksum entry missing file: {rel}")
        got = sha256_file(target)
        if got != expected:
            raise ValueError(f"SHA-256 mismatch for {rel}: expected {expected}, got {got}")
        checked += 1
    return checked


def safe_extract(tar_path: Path, staging: Path) -> Path:
    with tarfile.open(tar_path, "r:*") as tf:
        for member in tf.getmembers():
            p = Path(member.name)
            if p.is_absolute() or ".." in p.parts:
                raise ValueError(f"Unsafe tar member path: {member.name}")
            if member.issym() or member.islnk():
                raise ValueError(f"Links are not permitted in release bundle: {member.name}")
        tf.extractall(staging, filter="data")
    if (staging / "SHA256SUMS.txt").is_file():
        return staging
    subdirs = [d for d in staging.iterdir() if d.is_dir()]
    if len(subdirs) == 1 and (subdirs[0] / "SHA256SUMS.txt").is_file():
        return subdirs[0]
    raise RuntimeError("Could not locate SHA256SUMS.txt inside archive")


def install_tarball(tar_path: Path, dest: Path, expected_sha256: str | None = None) -> None:
    if expected_sha256:
        got = sha256_file(tar_path)
        if got != expected_sha256.lower():
            raise ValueError(f"Archive SHA-256 mismatch: expected {expected_sha256}, got {got}")
    with tempfile.TemporaryDirectory(prefix="lcr_r10_install_") as tmp:
        root_dir = safe_extract(tar_path, Path(tmp))
        n = verify_dir(root_dir)
        dest.parent.mkdir(parents=True, exist_ok=True)
        if dest.exists():
            shutil.rmtree(dest)
        shutil.copytree(root_dir, dest)
    total_mb = sum(p.stat().st_size for p in dest.rglob("*") if p.is_file()) / 1e6
    print(f"Installed R10-Open bundle -> {dest} ({n} verified files, {total_mb:.1f} MB)", flush=True)


def main():
    ap = argparse.ArgumentParser()
    src = ap.add_mutually_exclusive_group()
    src.add_argument("--url", help=f"HTTPS URL of R10-Open tarball (default: {DEFAULT_RELEASE_TAG} release)")
    src.add_argument("--from-file", type=Path, help="Path to local R10-Open tarball")
    ap.add_argument("--sha256", help="Expected SHA-256 of the tarball (defaults to pinned v0.2.0 hash for default URL)")
    ap.add_argument("--dest", type=Path, default=DEFAULT_DEST, help="Install directory (default: models/r10)")
    args = ap.parse_args()

    if args.from_file:
        install_tarball(args.from_file.resolve(), args.dest.resolve(), args.sha256)
    else:
        url = args.url or DEFAULT_URL
        sha = args.sha256 if args.sha256 is not None else (DEFAULT_SHA256 if url == DEFAULT_URL else None)
        if not url.startswith("https://"):
            ap.error("--url must use https://")
        with tempfile.TemporaryDirectory(prefix="lcr_r10_dl_") as tmp:
            dst_tar = Path(tmp) / "r10-open-bundle.tar.gz"
            print(f"Downloading {url} ...", flush=True)
            req = urllib.request.Request(url, headers={"User-Agent": "LeanClinicalReasoner-installer"})
            with urllib.request.urlopen(req, timeout=600) as r, open(dst_tar, "wb") as out:
                shutil.copyfileobj(r, out, length=1 << 20)
            install_tarball(dst_tar, args.dest.resolve(), sha)


if __name__ == "__main__":
    main()
