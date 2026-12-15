import glob
import sys
import zipfile


def problems(names):
    out = []
    roots = set()
    for name in names:
        top, sep, _ = name.partition("/")
        if not sep:
            out.append(f"{name}: a file at the zip root; CurseForge sends the file to review")
        else:
            roots.add(top)
    if not roots:
        out.append("no root folder; CurseForge needs ROOTFOLDER/ROOTFOLDER.toc")
    present = set(names)
    for top in sorted(roots):
        if f"{top}/{top}.toc" not in present:
            out.append(f"{top}/: no {top}/{top}.toc (case-sensitive); CurseForge sends the file to review")
    return out


def main(patterns):
    paths = [p for pat in patterns for p in glob.glob(pat)]
    if not paths:
        print("::error::no zip found to check")
        return 1
    bad = 0
    for path in paths:
        with zipfile.ZipFile(path) as z:
            found = problems(z.namelist())
        for line in found:
            print(f"::error::{path}: {line}")
        bad += len(found)
        if not found:
            print(f"{path}: layout fits CurseForge's rules")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
