"""Writes Info.plist. Run: python3 tools/make_plist.py"""
import plistlib

RAR = "com.rarlab.rar-archive"
OTHERS = ["public.zip-archive", "org.7-zip.7-zip-archive", "public.tar-archive", "org.gnu.gnu-zip-archive",
          "org.gnu.gnu-zip-tar-archive", "public.bzip2-archive", "org.tukaani.xz-archive"]
doc = lambda name, rank, **kw: {"CFBundleTypeName": name, "CFBundleTypeRole": "Viewer", "LSHandlerRank": rank, **kw}

plistlib.dump({
    "CFBundleIdentifier": "com.gminaya.mizip", "CFBundleName": "MiZip", "CFBundleDisplayName": "MiZip",
    "CFBundleExecutable": "MiZip", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0",
    "CFBundleVersion": "1", "CFBundleIconFile": "AppIcon", "CFBundleDevelopmentRegion": "es",
    "LSMinimumSystemVersion": "14.0", "LSUIElement": True, "NSHighResolutionCapable": True,
    "CFBundleDocumentTypes": [
        doc("Archivo RAR", "Default", LSItemContentTypes=[RAR]),
        doc("Archivo comprimido", "Alternate", LSItemContentTypes=OTHERS),
        doc("Archivo comprimido", "Alternate", CFBundleTypeExtensions=["zst", "tzst", "001", "cab", "arj", "lzh", "cbr", "cbz"]),
    ],
    # macOS has no RAR type of its own; keep it defined even if no other archiver is installed.
    "UTImportedTypeDeclarations": [{
        "UTTypeIdentifier": RAR, "UTTypeDescription": "Archivo RAR",
        "UTTypeConformsTo": ["public.data", "public.archive"],
        "UTTypeTagSpecification": {"public.filename-extension": ["rar", "r00"], "public.mime-type": ["application/vnd.rar", "application/x-rar-compressed"]},
    }],
}, open("Info.plist", "wb"))
