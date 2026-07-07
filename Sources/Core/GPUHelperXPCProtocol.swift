import Foundation

let gpuHelperLabel = "com.imnotbink.VitalsBar.GPUHelper"
let gpuHelperPlistName = "com.imnotbink.VitalsBar.GPUHelper.plist"

@objc(VBGPUHelperXPCProtocol)
protocol GPUHelperXPCProtocol {
    func helperStatus(reply: @escaping (NSString) -> Void)
    func latestGPUPercent(reply: @escaping (NSNumber?, NSString?) -> Void)
    /// Replies with an NSArray of NSDictionary {"name": NSString, "percent": NSNumber},
    /// sorted by GPU usage descending.
    func topGPUProcesses(reply: @escaping (NSArray?, NSString?) -> Void)
}

