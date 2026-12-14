// swift tools/prepare-macbook.swift /tmp/preview/mesh.json Assets/MacBook/model.scn
import SceneKit

struct Part: Decodable {
    let name: String
    let lid: Bool
    let gray: CGFloat
    let vertices: [[Float]]
    let uv: [[CGFloat]]
    let triangles: [[Int]]
}

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let parts = try JSONDecoder().decode([Part].self, from: Data(contentsOf: source))
let scene = SCNScene()
let base = SCNNode()
let lid = SCNNode()
base.name = "base"
lid.name = "lid"
lid.position = SCNVector3(0, 0.0022, -0.105)
scene.rootNode.addChildNode(base)
scene.rootNode.addChildNode(lid)

for part in parts {
    // Blender Z 向上，SceneKit Y 向上。按面拆分顶点以保留倒角边界。
    let points = part.vertices.map { SIMD3<Float>($0[0], $0[2], -$0[1]) / 1000 }
    var vertices = [SCNVector3]()
    var normals = [SCNVector3]()
    var uv = [CGPoint]()
    for face in part.triangles {
        let a = points[face[0]], b = points[face[1]], c = points[face[2]]
        let normal = simd_normalize(simd_cross(b-a, c-a))
        for index in face {
            let p = points[index]
            vertices.append(SCNVector3(p))
            normals.append(SCNVector3(normal))
            if !part.uv.isEmpty {
                let point = part.uv[index]
                uv.append(CGPoint(x: point[0], y: 1-point[1]))
            }
        }
    }
    var sources = [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)]
    if !uv.isEmpty { sources.append(SCNGeometrySource(textureCoordinates: uv)) }
    let element = SCNGeometryElement(indices: vertices.indices.map(Int32.init), primitiveType: .triangles)
    let geometry = SCNGeometry(sources: sources, elements: [element])
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.diffuse.contents = NSColor(srgbRed: part.gray, green: part.gray, blue: part.gray * 1.04, alpha: 1)
    material.metalness.contents = ["aluminum", "trackpad", "shell"].contains(part.name) ? 0.62 : 0
    material.roughness.contents = part.name == "keys" ? 0.85 : 0.48
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.name = part.name
    (part.lid ? lid : base).addChildNode(node)
}
precondition(scene.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: nil, delegate: nil))
