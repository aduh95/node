#!/usr/bin/env python3
"""Rewrite a GitHub/git-format-patch header and commit message for cherry-picks."""

from __future__ import annotations

import argparse
import re
import sys


def rewrite_patch(
    data: str,
    *,
    prefix: str = "",
    prefix_subject: bool = True,
    prefix_body_title: bool = False,
    short_hash: int | None = None,
    strip_patch_tag: bool = True,
    suffix: str = "",
) -> str:
    normalized = data.replace("\r\n", "\n")

    from_match = re.match(r"^From ([0-9a-fA-F]+)(.*)$", normalized, re.M)
    orig_hash = from_match.group(1) if from_match else ""
    display_hash = orig_hash[:short_hash] if (orig_hash and short_hash) else orig_hash

    parts = re.split(r"\n\n", normalized, maxsplit=1)
    if len(parts) < 2:
        return data

    headers, rest = parts

    subject_match = re.search(
        r"^Subject:\s*(.+?)(?=\n[^\s]|\Z)", headers, re.M | re.S
    )
    clean_title = ""
    if subject_match:
        orig_title = re.sub(r"\n[ \t]+", " ", subject_match.group(1)).strip()
        clean_title = (
            re.sub(r"^\[PATCH[^\]]*\]\s*", "", orig_title)
            if strip_patch_tag
            else orig_title
        )

        subject_prefix = prefix if prefix_subject else ""
        new_subject = (
            f"Subject: {subject_prefix}cherry-pick {display_hash}"
            if display_hash
            else f"Subject: {subject_prefix}cherry-pick"
        )
        headers = re.sub(
            r"^Subject:\s*.+?(?=\n[^\s]|\Z)",
            new_subject,
            headers,
            count=1,
            flags=re.M | re.S,
        )

    diff_split = re.split(r"(?m)^---\s*$", rest, maxsplit=1)
    msg = diff_split[0].strip("\n")
    tail = "---" + diff_split[1] if len(diff_split) == 2 else ""

    body_title = (f"{prefix}{clean_title}" if prefix_body_title else clean_title)
    indented_title = f"    {body_title}" if body_title else ""

    if msg:
        indented_body = "\n".join(
            ("    " + line if line else "") for line in msg.splitlines()
        )
        new_msg = (
            f"Original commit message:\n\n{indented_title}\n\n{indented_body}"
        )
    else:
        new_msg = f"Original commit message:\n\n{indented_title}"

    return f"{headers}\n\n{new_msg}\n{suffix}\n{tail}"


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Transform a git patch for cherry-pick tracking."
    )
    parser.add_argument(
        "patch_file",
        nargs="?",
        help="Input .patch file (reads stdin if omitted).",
    )
    parser.add_argument(
        "-p",
        "--prefix",
        default="",
        help="Prefix to apply to the replaced commit title (e.g. '[v2.1] ').",
    )
    parser.add_argument(
        "--suffix",
        default="",
        help="Suffix to apply to the replaced commit body (e.g. '[v2.1] ').",
    )
    parser.add_argument(
        "--no-subject-prefix",
        action="store_true",
        help="Do not prepend --prefix to the Subject: header.",
    )
    parser.add_argument(
        "--prefix-body-title",
        action="store_true",
        help="Also prepend --prefix to the indented original title in the body.",
    )
    parser.add_argument(
        "--short-hash",
        type=int,
        metavar="N",
        help="Truncate the commit hash in Subject: to N characters.",
    )
    parser.add_argument(
        "--keep-patch-tag",
        action="store_true",
        help="Keep a leading [PATCH ...] tag on the extracted title.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    if args.patch_file:
        with open(args.patch_file, "r", encoding="utf-8", errors="replace") as f:
            data = f.read()
    else:
        data = sys.stdin.read()

    result = rewrite_patch(
        data,
        prefix=args.prefix,
        prefix_subject=not args.no_subject_prefix,
        prefix_body_title=args.prefix_body_title,
        short_hash=args.short_hash,
        strip_patch_tag=not args.keep_patch_tag,
        suffix=args.suffix,
    )
    sys.stdout.write(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
