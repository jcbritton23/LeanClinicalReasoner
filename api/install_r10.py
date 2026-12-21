"""Install and verify a self-hosted R10 release bundle into models/r10/.

Usage:
  # Install from a published GitHub Release tarball + checksums
  python3 api/install_r10.py --url https://github.com/jcbritton23/LeanClinicalReasoner/releases/download/TAG/r10-bundle-TAG.tar.gz

  # Or install from a locally staged tarball
  python3 api/install_r10.py --from-file dist/r10-bundle-v0.2.0.tar.gz
"""
import argparse
import hashlib
import os
import shutil
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DEST = ROOT / "models" / "r10"
REQUIRED_FILES = [
    "r10MbVA.pt",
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
    # Accept either flat archive or single top-level directory (e.g. r10/)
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
    print(f"Installed R10 bundle -> {dest} ({n} verified files, {total_mb:.1f} MB)", flush=True)


def main():
    ap = argparse.ArgumentParser()
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--url", help="HTTPS URL of r10-bundle tarball")
    src.add_argument("--from-file", type=Path, help="Path to local r10-bundle tarball")
    ap.add_argument("--sha256", help="Optional expected SHA-256 of the tarball")
    ap.add_argument("--dest", type=Path, default=DEFAULT_DEST, help="Install directory (default: models/r10)")
    args = ap.parse_args()

    if args.from_file:
        install_tarball(args.from_file.resolve(), args.dest.resolve(), args.sha256)
    else:
        if not args.url.startswith("https://"):
            ap.error("--url must use https://")
        with tempfile.TemporaryDirectory(prefix="lcr_r10_dl_") as tmp:
            dst_tar = Path(tmp) / "r10-bundle.tar.gz"
            print(f"Downloading {args.url} ...", flush=True)
            req = urllib.request.Request(args.url, headers={"User-Agent": "LeanClinicalReasoner-installer"})
            with urllib.request.urlopen(req, timeout=300) as r, open(dst_tar, "wb") as out:
                shutil.copyfileobj(r, out, length=1 << 20)
            install_tarball(dst_tar, args.dest.resolve(), args.sha256)


if __name__ == "__main__":
    main()
