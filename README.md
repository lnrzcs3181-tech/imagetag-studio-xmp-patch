# ImageTag Studio XMP Patch

这是为 [HooooolyShift/imagetag-studio](https://github.com/HooooolyShift/imagetag-studio) 维护的社区补丁仓库。

当前补丁：**v1.8.0**  
目标应用：**图片标签工坊 v1.5.2**  
补丁分支：`feature/xmp-sync-review-ui`

## 快速安装

1. 完全退出图片标签工坊。
2. 下载或克隆本仓库。
3. 双击 `安装补丁.cmd`。
4. 安装器会自动查找 v1.5.2 安装目录；找不到时会弹出目录选择窗口。
5. 安装完成后重新启动图片标签工坊。

也可以指定目录安装：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\install_patch.ps1" -TargetRoot "图片标签工坊安装目录"
```

安装器会：

- 校验补丁文件 SHA-256；
- 检查目标程序版本；
- 备份所有将被替换的原文件；
- 安装后再次校验 SHA-256；
- 提示完全退出并重启程序。

完整安装说明见 [`安装说明.md`](安装说明.md)。

## 更新内容

- XMP 新建、合并更新、外部字段保留、损坏保护和原子写入。
- 重名图片与 XMP 成对自动编号，并拆分原共用 XMP。
- 导入、复制、重命名图片时同步处理 XMP。
- 已生效标签、分级或中文名变化后自动同步 XMP。
- 持久化自动同步队列、修订号保护和失败回退。
- 缩略图绿色 `XMP✓` / 橙色 `XMP!` 同步角标。
- 审核工作台默认全屏。
- 顶部“一键审核”自动确认全部待审 AI 标签，并触发后续 XMP 与收录流程。
- 右键图片删除，图片与 XMP 成组移入回收站。
- 右键“移动图片到…”，图片、XMP、数据库路径和重名编号一起迁移。
- 右键刷新重新扫描已登记目录，并对外部移动图片重新关联原数据库记录。
- 左键浏览预览全屏，修复方向键翻页，并在预览右侧显示中英文标签。
- 右侧标签显示中英文，支持中文名编辑和中文搜索。

详细说明见 [`提交说明.md`](提交说明.md)。

## 上游提交

仓库内提供只包含 7 个功能源码文件的干净补丁：

```text
上游提交_v1.8.0.patch
```

建议上游分支：

```text
feature/xmp-sync-review-ui
```

在干净的上游 `v1.5.2` 源码上叠加补丁后，以下官方自检通过：

```text
tools/uicheck.py
tools/graphcheck.py
tools/namingcheck.py
tools/reviewtagcheck.py
tools/reviewthumbcheck.py
tools/tagfiltercheck.py
```

## 仓库文件

| 文件 | 说明 |
| --- | --- |
| `安装补丁.cmd` | Windows 一键安装入口 |
| `install_patch.ps1` | 安装、版本检测、备份和哈希校验 |
| `payload/` | 补丁源码与可执行文件 |
| `安装说明.md` | 完整功能与安装说明 |
| `提交说明.md` | 上游提交、PR 标题、功能清单与验证结果 |
| `上游提交_v1.8.0.patch` | 仅包含功能源码的 Git 补丁 |
| `VERSION.txt` | 补丁和目标版本信息 |

## 说明

- 本仓库不是上游官方 Release。
- 使用前请阅读安装说明并保留原文件备份。
- 上游项目当前未提供 `LICENSE` 文件；涉及再分发或商业使用前请先确认上游授权。
