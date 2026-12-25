#!/usr/bin/env python3
"""Generate the Finder assistant's blank ECMA-376 Transitional documents offline."""

import argparse
import hashlib
from pathlib import Path
from textwrap import dedent
from zipfile import ZIP_STORED, ZipFile, ZipInfo


PACKAGE = "http://schemas.openxmlformats.org/package/2006"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
WORD = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
SHEET = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
PRESENTATION = "http://schemas.openxmlformats.org/presentationml/2006/main"
DRAWING = "http://schemas.openxmlformats.org/drawingml/2006/main"
MIME = "application/vnd.openxmlformats-officedocument"


def content_types(parts):
    overrides = "\n".join(
        f'<Override PartName="/{path}" ContentType="{MIME}.{kind}+xml"/>'
        for path, kind in sorted(parts.items())
    )
    return (
        f'<Types xmlns="{PACKAGE}/content-types">\n'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\n'
        '<Default Extension="xml" ContentType="application/xml"/>\n'
        f'{overrides}\n</Types>'
    )


def relationships(*targets):
    entries = "\n".join(
        f'<Relationship Id="rId{index}" Type="{REL}/{kind}" Target="{path}"/>'
        for index, (kind, path) in enumerate(targets, start=1)
    )
    return f'<Relationships xmlns="{PACKAGE}/relationships">\n{entries}\n</Relationships>'


def word_parts():
    return {
        "[Content_Types].xml": content_types({"word/document.xml": "wordprocessingml.document.main"}),
        "_rels/.rels": relationships(("officeDocument", "word/document.xml")),
        "word/document.xml": f'<w:document xmlns:w="{WORD}"><w:body><w:p/></w:body></w:document>',
    }


def excel_parts():
    return {
        "[Content_Types].xml": content_types({
            "xl/workbook.xml": "spreadsheetml.sheet.main",
            "xl/worksheets/sheet1.xml": "spreadsheetml.worksheet",
        }),
        "_rels/.rels": relationships(("officeDocument", "xl/workbook.xml")),
        "xl/workbook.xml": f'''
            <workbook xmlns="{SHEET}" xmlns:r="{REL}">
                <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
            </workbook>
        ''',
        "xl/_rels/workbook.xml.rels": relationships(("worksheet", "worksheets/sheet1.xml")),
        "xl/worksheets/sheet1.xml": f'<worksheet xmlns="{SHEET}"><sheetData/></worksheet>',
    }


def theme():
    colors = {
        "dk1": "000000", "lt1": "FFFFFF", "dk2": "213344", "lt2": "EDF0F3",
        "accent1": "305DA6", "accent2": "B64C32", "accent3": "46744B", "accent4": "795791",
        "accent5": "287F91", "accent6": "C58131", "hlink": "0056AD", "folHlink": "704184",
    }
    color_scheme = "".join(f'<a:{key}><a:srgbClr val="{value}"/></a:{key}>' for key, value in colors.items())
    fill = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    lines = "".join(
        f'<a:ln w="{width}">{fill}<a:prstDash val="solid"/></a:ln>'
        for width in (9525, 19050, 28575)
    )
    effects = '<a:effectStyle><a:effectLst/></a:effectStyle>' * 3
    return f'''
        <a:theme xmlns:a="{DRAWING}" name="Blank">
            <a:themeElements>
                <a:clrScheme name="Blank">{color_scheme}</a:clrScheme>
                <a:fontScheme name="Blank">
                    <a:majorFont><a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>
                    <a:minorFont><a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont>
                </a:fontScheme>
                <a:fmtScheme name="Blank">
                    <a:fillStyleLst>{fill * 3}</a:fillStyleLst>
                    <a:lnStyleLst>{lines}</a:lnStyleLst>
                    <a:effectStyleLst>{effects}</a:effectStyleLst>
                    <a:bgFillStyleLst>{fill * 3}</a:bgFillStyleLst>
                </a:fmtScheme>
            </a:themeElements>
        </a:theme>
    '''


def powerpoint_parts():
    namespaces = f'xmlns:p="{PRESENTATION}" xmlns:a="{DRAWING}" xmlns:r="{REL}"'
    tree = (
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/>'
        '<p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm>'
        '<a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/>'
        '</a:xfrm></p:grpSpPr></p:spTree></p:cSld>'
    )
    inherit_colors = '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>'
    return {
        "[Content_Types].xml": content_types({
            "ppt/presentation.xml": "presentationml.presentation.main",
            "ppt/slides/slide1.xml": "presentationml.slide",
            "ppt/slideLayouts/slideLayout1.xml": "presentationml.slideLayout",
            "ppt/slideMasters/slideMaster1.xml": "presentationml.slideMaster",
            "ppt/theme/theme1.xml": "theme",
        }),
        "_rels/.rels": relationships(("officeDocument", "ppt/presentation.xml")),
        "ppt/presentation.xml": f'''
            <p:presentation {namespaces}>
                <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
                <p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst>
                <p:sldSz cx="12192000" cy="6858000"/>
                <p:notesSz cx="6858000" cy="9144000"/>
            </p:presentation>
        ''',
        "ppt/_rels/presentation.xml.rels": relationships(
            ("slideMaster", "slideMasters/slideMaster1.xml"), ("slide", "slides/slide1.xml"),
        ),
        "ppt/slides/slide1.xml": f'<p:sld {namespaces}>{tree}{inherit_colors}</p:sld>',
        "ppt/slides/_rels/slide1.xml.rels": relationships(("slideLayout", "../slideLayouts/slideLayout1.xml")),
        "ppt/slideLayouts/slideLayout1.xml": (
            f'<p:sldLayout {namespaces} type="blank" preserve="1">{tree}{inherit_colors}</p:sldLayout>'
        ),
        "ppt/slideLayouts/_rels/slideLayout1.xml.rels": relationships(("slideMaster", "../slideMasters/slideMaster1.xml")),
        "ppt/slideMasters/slideMaster1.xml": f'''
            <p:sldMaster {namespaces}>
                {tree}
                <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2"
                    accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6"
                    hlink="hlink" folHlink="folHlink"/>
                <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
            </p:sldMaster>
        ''',
        "ppt/slideMasters/_rels/slideMaster1.xml.rels": relationships(
            ("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml"),
        ),
        "ppt/theme/theme1.xml": theme(),
    }


def write_template(path, parts):
    with ZipFile(path, "w") as archive:
        for name, xml in sorted(parts.items()):
            entry = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            entry.compress_type = ZIP_STORED
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            payload = ('<?xml version="1.0" encoding="UTF-8"?>\n' + dedent(xml).strip() + '\n').encode("utf-8")
            archive.writestr(entry, payload)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=Path(__file__).resolve().parents[1] / "Resources/Finder/Templates")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name, parts in (("Blank.docx", word_parts()), ("Blank.xlsx", excel_parts()), ("Blank.pptx", powerpoint_parts())):
        path = args.out / name
        write_template(path, parts)
        print(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {name}")


if __name__ == "__main__":
    main()
