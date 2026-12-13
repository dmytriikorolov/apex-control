import ApexKit
import Foundation
import IOKit.ps

/// Sample only the selected widget, at most once per second.
final class Dashboard {
    private var previous: (UInt64, UInt64)?
    private var sampleTime = -1
    private var cached = ""
    private var mode: Preferences.Display?

    func sample(_ display: Preferences.Display, second: Int) -> String {
        if second == sampleTime && display == mode { return cached }
        mode = display
        sampleTime = second
        cached = display == .battery ? battery() : resources()
        return cached
    }

    private func battery() -> String {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return "—" }
        for item in list {
            guard let data = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  data["Type"] as? String == "InternalBattery",
                  let capacity = data["Current Capacity"] as? Int else { continue }
            return "\(capacity)%" + (data["Is Charging"] as? Bool == true ? " +" : "")
        }
        return "AC"
    }

    private func resources() -> String {
        var ticks = host_cpu_load_info()
        var vm = vm_statistics64()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: ticks) / 4)
        let cpuResult = withUnsafeMutablePointer(to: &ticks) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / 4)
        let vmResult = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard cpuResult == KERN_SUCCESS, vmResult == KERN_SUCCESS else { return "—" }
        let (user, system, idle, nice) = ticks.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        let total = busy + UInt64(idle)
        defer { previous = (busy, total) }
        let pages = UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        let ram = pages * UInt64(vm_kernel_page_size) * 100 / ProcessInfo.processInfo.physicalMemory
        guard let (lastBusy, lastTotal) = previous, total > lastTotal, busy >= lastBusy else { return "…" }
        return "\((busy-lastBusy)*100/(total-lastTotal))/\(ram)%"
    }
}
