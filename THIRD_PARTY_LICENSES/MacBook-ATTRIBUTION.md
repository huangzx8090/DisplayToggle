# 设置窗口中的设备模型和摄影棚环境

当前机身、键盘和壁纸由项目内脚本生成。运行应用无需安装 Blender。
在 macOS 项目根目录使用 Python 3.10+、Pillow、Blender 5 和 Swift 可重建模型。中间目录会保留带贴图的可编辑 `Pingheng.blend`。上盖各部件共用 `Lid • X` 转轴。

```bash
out=$(mktemp -d)
python3 tools/keycaps.py "$out"
swiftc DisplayWallpaper.swift tools/export-wallpaper.swift -o "$out/export-wallpaper"
"$out/export-wallpaper" "$out/screen.png"
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P tools/macbook.py -- "$out"
swift tools/prepare-macbook.swift "$out/mesh.json" Assets/MacBook/model.scn
cp "$out"/{keys,screen,shadow}.png Assets/MacBook/
```

摄影棚环境使用 Poly Haven 的 **Studio Small 09**，来源：https://polyhaven.com/a/studio_small_09 ，许可为 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)，完整条款见 `PolyHaven-CC0-1.0.txt`。

## 旧版模型署名

当前版本已移除以下模型及配套纹理。旧版来源和转换工具可查阅 Git 历史。

**2021 Macbook Pro 14" (M1 Pro / M1 Max)**，作者 **akshatmittal**。

- 原始作品：https://sketchfab.com/3d-models/2021-macbook-pro-14-m1-pro-m1-max-f6b0b940fb6a4286b18a674ef32af2d3
- 许可：[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，完整条款见 `MacBook-CC-BY-4.0.txt`。
- 获取途径：Objaverse 的公开原始 GLB 镜像；原文件 SHA256 为 `a0e7369e062cb29fd12a7c91c3cf6120e5ab65cfc3dfc428a57139162d6e144d`。地址见旧版  `Assets/MacBook/model.json`。
- 改动：将原有几何和 PNG 纹理转为 SceneKit 资源，烘焙单位缩放，为已有上盖和底座分组命名并设置铰链支点；在运行时调整灯光及屏幕亮灭材质。保留原模型三角网格和纹理，不声称模型为本项目原创。
