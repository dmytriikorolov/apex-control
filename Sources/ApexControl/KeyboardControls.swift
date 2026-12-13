import ApexKit
import SwiftUI

struct KeyboardControls: View {
    @ObservedObject var model: Controller
    @State private var selected: Set<UInt8> = [4,7,22,26]
    @State private var groupDepth = 10.0
    @State private var sensitivity = 2.0
    @State private var depth = 18.0
    @State private var source: UInt8 = 4
    @State private var target: UInt8 = 4

    private var keys: [Key] {
        model.keys.filter { $0.id != 0xf0 && $0.id != 0xfb }
    }
    private var unavailable: Bool { model.usingKeyboardControls || model.identity == nil || model.keyboardBusy }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                Text("Live switch settings").font(.headline)
                Text("These controls change the keyboard’s live settings. Reload an onboard profile to return to its saved values.")
                    .foregroundStyle(.secondary)
                SettingRow("Actuation", detail: "Set the same depth on all adjustable switches.") {
                    Slider(value: $depth, in: 1...40, step: 1) { Text("Actuation depth") }.frame(width: 145)
                    Text(depth / 10, format: .number.precision(.fractionLength(1)))
                        .monospacedDigit()
                    Text("mm").foregroundStyle(.secondary)
                    Button("Apply to All") { model.setActuation(level: Int(depth)) }.disabled(unavailable)
                }
                Divider()
                SettingRow("Rapid Trigger", detail: "Set the release mode on all adjustable switches.") {
                    Button("Disable") { model.setRapidTrigger(false) }.disabled(unavailable)
                    Button("Enable") { model.setRapidTrigger(true) }.disabled(unavailable)
                }
                Divider()
                SettingRow("Rapid Tap", detail: "Toggle the key pairs currently configured on the keyboard.") {
                    Button("Disable") { model.setRapidTap(false) }.disabled(unavailable)
                    Button("Enable") { model.setRapidTap(true) }.disabled(unavailable)
                }
            }
            Card {
                DisclosureGroup("Per-key settings · experimental") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Each button replaces the indicated setting on all 68 switches. Selected keys are highlighted. Reload the onboard profile to revert.")
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))]) {
                            ForEach(keys.filter { KeyboardConfiguration.analogKeys.contains($0.id) }) { key in
                                Button(label(key)) {
                                    if selected.contains(key.id) { selected.remove(key.id) }
                                    else { selected.insert(key.id) }
                                }.buttonStyle(.borderedProminent).tint(selected.contains(key.id) ? .blue : .gray)
                            }
                        }
                        HStack {
                            Button("WASD") { selected = [4,7,22,26] }
                            Button("Clear") { selected = [] }
                            Text("Other keys use the Actuation slider above.")
                        }
                        SettingRow("Selected keys · \(String(format: "%.1f", groupDepth / 10)) mm") {
                            Slider(value: $groupDepth, in: 1...40, step: 1).frame(width: 135)
                            Button("Apply depths") {
                                model.setActuation(level: Int(depth), overrides: Dictionary(uniqueKeysWithValues:
                                    selected.map { ($0, Int(groupDepth)) }))
                            }.disabled(unavailable || selected.isEmpty)
                        }
                        SettingRow("Rapid Trigger") {
                            Button("Enable only on selection") {
                                model.setRapidTrigger(false, overrides: Dictionary(uniqueKeysWithValues: selected.map { ($0, true) }))
                            }.disabled(unavailable || selected.isEmpty)
                        }
                        SettingRow("Sensitivity · all switches") {
                            Slider(value: $sensitivity, in: 1...10, step: 1).frame(width: 135)
                            Text("\(sensitivity / 10, specifier: "%.1f") mm")
                            Button("Apply sensitivity") { model.setSensitivity(Int(sensitivity)) }.disabled(unavailable)
                        }
                    }.padding(.top, 12)
                }
            }
            Card {
                SettingRow("Base-layer remapping", detail: "Read the current map, then replace one ordinary key binding.") {
                    Button("Read Bindings") { model.readKeyboardBindings() }.disabled(unavailable)
                }
                if let binding = model.keyboardBindings[source] {
                    Divider()
                    SettingRow("Key", detail: description(binding)) {
                        keyPicker("Key", selection: $source)
                        keyPicker("Send", selection: $target)
                    }
                    HStack {
                        Spacer()
                        Button("Use Default") { model.remapKey(source, to: source) }.disabled(unavailable)
                        Button("Apply Binding") { model.remapKey(source, to: target) }
                            .buttonStyle(.borderedProminent).disabled(unavailable)
                    }
                }
            }
            if let notice = model.keyboardNotice {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func keyPicker(_ title: String, selection: Binding<UInt8>) -> some View {
        Picker(title, selection: selection) {
            ForEach(keys) { key in Text(label(key)).tag(key.id) }
        }.frame(width: 155)
    }

    private func description(_ binding: [UInt8]) -> String {
        if binding.count == 5, binding[0] == 0x51, binding.suffix(3).allSatisfy({ $0 == 0 }),
           let key = keys.first(where: { $0.id == binding[1] }) {
            return "Currently sends " + label(key)
        }
        return "This key currently has a custom binding."
    }

    private func label(_ key: Key) -> String {
        if (224...227).contains(key.id) { return "Left " + key.label }
        if (228...231).contains(key.id) { return "Right " + key.label }
        return key.label
    }
}
