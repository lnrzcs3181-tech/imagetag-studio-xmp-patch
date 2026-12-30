"""新建或更新图片的外部 XMP 侧车文件。

这里只维护本程序导出的标签：

- 标准关键词写入 ``dc:subject``，供 XnView 等软件读取；
- 本程序上次写入的标签另存到私有 XMP 属性，更新时可只撤销上次导出的部分，
  保留用户或其它软件原本已有的关键词和其它 XMP 字段；
- 写文件使用同目录临时文件 + 原子替换，解析失败时绝不覆盖原文件。
"""
from __future__ import annotations

import os
import tempfile
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path
from typing import Iterable


XMP_NS = "adobe:ns:meta/"
RDF_NS = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
DC_NS = "http://purl.org/dc/elements/1.1/"
IMTS_NS = "https://github.com/HooooolyShift/imagetag-studio/ns/1.0/"

ET.register_namespace("x", XMP_NS)
ET.register_namespace("rdf", RDF_NS)
ET.register_namespace("dc", DC_NS)
ET.register_namespace("imts", IMTS_NS)

_XML_DECLARATION = b'<?xml version="1.0" encoding="utf-8"?>\n'
_PACKET_BEGIN = (
    b'<?xpacket begin="\xef\xbb\xbf" id="W5M0MpCehiHzreSzNTczkc9d"?>\n'
)
_PACKET_END = b'\n<?xpacket end="w"?>\n'


class XMPError(ValueError):
    """现有 XMP 无法安全解析或更新。"""


def _q(namespace: str, name: str) -> str:
    return f"{{{namespace}}}{name}"


def xmp_path_for_image(image_path: Path | str) -> Path:
    """返回标准 XMP sidecar 路径，例如 ``001.jpg -> 001.xmp``。"""
    return Path(image_path).with_suffix(".xmp")


def _clean_tags(tags: Iterable[str]) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for raw in tags or ():
        # XMP/XML 1.0 不接受这些控制字符；标签里的换行统一成空格。
        text = " ".join(str(raw).replace("\x00", "").split())
        text = "".join(
            ch for ch in text
            if ch in "\t\n\r" or ord(ch) >= 0x20
        ).strip()
        if text and text not in seen:
            seen.add(text)
            out.append(text)
    return out


def _new_root() -> ET.Element:
    from .config import VERSION

    root = ET.Element(_q(XMP_NS, "xmpmeta"))
    root.set(_q(XMP_NS, "xmptk"), f"ImageTag Studio {VERSION}")
    return root


def _find_rdf(root: ET.Element) -> ET.Element:
    rdf = root if root.tag == _q(RDF_NS, "RDF") else root.find(f".//{_q(RDF_NS, 'RDF')}")
    if rdf is None:
        raise XMPError("现有 .xmp 中没有 rdf:RDF")
    return rdf


def _description(rdf: ET.Element) -> ET.Element:
    for child in rdf:
        if child.tag == _q(RDF_NS, "Description"):
            return child
    desc = ET.Element(_q(RDF_NS, "Description"))
    desc.set(_q(RDF_NS, "about"), "")
    rdf.insert(0, desc)
    return desc


def _bag_values(parent: ET.Element, prop_ns: str, prop_name: str) -> list[str]:
    """读取属性元素（及其 rdf:Bag）中的文本。"""
    out: list[str] = []
    for prop in parent.findall(_q(prop_ns, prop_name)):
        for li in prop.findall(f".//{_q(RDF_NS, 'li')}"):
            text = "".join(li.itertext()).strip()
            if text:
                out.append(text)
    return out


def _all_values(root: ET.Element, rdf: ET.Element, prop_ns: str, prop_name: str) -> list[str]:
    # 主要格式：rdf:Description 下的属性元素。也兼容属性元素直接挂在 rdf:RDF 下。
    out = _bag_values(rdf, prop_ns, prop_name)
    for desc in rdf.findall(_q(RDF_NS, "Description")):
        out.extend(_bag_values(desc, prop_ns, prop_name))
    return out


def _remove_property(rdf: ET.Element, prop_ns: str, prop_name: str) -> None:
    tag = _q(prop_ns, prop_name)
    for parent in [rdf, *rdf.findall(_q(RDF_NS, "Description"))]:
        for child in list(parent):
            if child.tag == tag:
                parent.remove(child)
        # 极少数 XMP 会把简单值写成属性，也一并移走。
        if tag in parent.attrib:
            del parent.attrib[tag]


def _append_bag(parent: ET.Element, namespace: str, name: str, values: list[str]) -> None:
    prop = ET.SubElement(parent, _q(namespace, name))
    bag = ET.SubElement(prop, _q(RDF_NS, "Bag"))
    for value in values:
        li = ET.SubElement(bag, _q(RDF_NS, "li"))
        li.text = value


def render_xmp(tags: Iterable[str], existing: bytes | None = None) -> bytes:
    """把标签序列化成完整 XMP 包；``existing`` 非空时在其上合并更新。"""
    wanted = _clean_tags(tags)

    if existing and existing.strip():
        try:
            root = ET.fromstring(existing)
        except ET.ParseError as e:
            raise XMPError(f"XML 解析失败：{e}") from e
        rdf = _find_rdf(root)
    else:
        root = _new_root()
        rdf = ET.SubElement(root, _q(RDF_NS, "RDF"))

    current_keywords = _all_values(root, rdf, DC_NS, "subject")
    previous_managed = _all_values(root, rdf, IMTS_NS, "ManagedKeywords")

    # 先移除上一次由本程序写入的关键词，再保留外部软件原有的关键词。
    remove = Counter(previous_managed)
    external: list[str] = []
    for value in current_keywords:
        if remove[value]:
            remove[value] -= 1
        else:
            external.append(value)

    merged: list[str] = []
    seen: set[str] = set()
    for value in [*external, *wanted]:
        if value not in seen:
            seen.add(value)
            merged.append(value)

    _remove_property(rdf, DC_NS, "subject")
    _remove_property(rdf, IMTS_NS, "ManagedKeywords")
    desc = _description(rdf)
    _append_bag(desc, DC_NS, "subject", merged)
    _append_bag(desc, IMTS_NS, "ManagedKeywords", wanted)

    ET.indent(root, space="  ")
    body = ET.tostring(root, encoding="utf-8", xml_declaration=False)
    return _XML_DECLARATION + _PACKET_BEGIN + body + _PACKET_END


def _atomic_write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(
        prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent)
    )
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def update_xmp_sidecar(
    image_path: Path | str,
    tags: Iterable[str],
    seed_xmp: bytes | None = None,
) -> Path:
    """新建或更新图片的同名 ``.xmp``，返回目标路径。

    ``seed_xmp`` 用于拆分重名图片共用的一份旧 XMP：目标尚不存在时，以这份原始
    XMP 为底稿合并当前标签，保留原有关键词和其它字段。
    """
    src = Path(image_path)
    target = xmp_path_for_image(src)
    existing = target.read_bytes() if target.exists() else seed_xmp
    payload = render_xmp(tags, existing)
    _atomic_write(target, payload)
    return target
