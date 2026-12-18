import Foundation

func dtlog(_ value: String) {}

@main
struct BrightnessKeysTests {
    static func main() {
        precondition(BrightnessStep.hardware(page: 7, usage: 58) == -1)
        precondition(BrightnessStep.hardware(page: 7, usage: 59) == 1)
        precondition(BrightnessStep.hardware(page: 7, usage: 60) == nil)
        precondition(BrightnessStep.hardware(page: 12, usage: 58) == nil)
        precondition(BrightnessStep.decode(subtype: 8, data: 0x20a00) == 1)
        precondition(BrightnessStep.decode(subtype: 8, data: 0x30a01) == -1)
        precondition(BrightnessStep.decode(subtype: 8, data: 0x20b00) == nil)
        precondition(BrightnessStep.decode(subtype: 8, data: 0x10a00) == nil)
        precondition(BrightnessStep.decode(subtype: 1, data: 0x20a00) == nil)
        precondition(BrightnessStep.target(current: 20, steps: 1) == 25)
        precondition(BrightnessStep.target(current: 20, steps: -12) == 10)
        precondition(BrightnessStep.target(current: 5, steps: -1) == 5)
        precondition(BrightnessStep.target(current: 95, steps: 20) == 100)
        precondition(BrightnessStep.target(current: 23, steps: -1, increment: 1) == 22)
        precondition(BrightnessStep.target(current: 23, steps: 1, increment: 2) == 25)
        precondition(BrightnessStep.target(current: 13, steps: -1, increment: 10) == 10)
        precondition(BrightnessStep.target(current: 50, steps: 1, increment: 0) == 55)
        let burst = BrightnessBurst(10)
        burst.advance(-1)
        burst.advance(1)
        precondition(burst.current == 15)
        burst.advance(19)
        precondition(burst.current == 100)
        print("PASS: 连按亮度按目标值合并，触底后反向按键立即生效")
        print("PASS: 亮度键、重复、释放、非亮度事件和连续调节边界")
    }
}
