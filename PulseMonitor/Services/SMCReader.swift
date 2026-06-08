import Foundation
import IOKit
import IOKit.hid

private let kSMCHandleYPCEvent: UInt32 = 2
private let kSMCReadKey: UInt8 = 5
private let kSMCGetKeyInfo: UInt8 = 9

typealias SMCBytesTuple = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private let emptySMCBytes: SMCBytesTuple = (
    0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0
)

struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var releaseVersion: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyInfoData {
    var dataSize: IOByteCount32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

struct SMCParamStruct {
    var key: UInt32 = 0
    var vers: SMCVersion = SMCVersion()
    var pLimitData: SMCPLimitData = SMCPLimitData()
    var keyInfo: SMCKeyInfoData = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytesTuple = emptySMCBytes
}

final class SMCReader {
    private struct RawKeyPayload {
        let bytes: [UInt8]
        let type: UInt32
    }

    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: SMCKeyInfoData] = [:]

    init?() {
        guard openService() else {
            return nil
        }
    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
        }
    }

    private func openService() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            return false
        }
        defer { IOObjectRelease(service) }

        var conn: io_connect_t = 0
        let result = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard result == KERN_SUCCESS else {
            return false
        }

        connection = conn
        return true
    }

    func callSMC(_ input: SMCParamStruct) -> SMCParamStruct {
        guard connection != 0 else {
            return SMCParamStruct()
        }

        var inputStruct = input
        var outputStruct = SMCParamStruct()
        let inputSize = MemoryLayout<SMCParamStruct>.stride
        var outputSize = MemoryLayout<SMCParamStruct>.stride

        let result = withUnsafeMutablePointer(to: &inputStruct) { inputPointer in
            withUnsafeMutablePointer(to: &outputStruct) { outputPointer in
                IOConnectCallStructMethod(
                    connection,
                    kSMCHandleYPCEvent,
                    inputPointer,
                    inputSize,
                    outputPointer,
                    &outputSize
                )
            }
        }

        guard result == KERN_SUCCESS else {
            return SMCParamStruct()
        }

        return outputStruct
    }

    func readKey(_ key: String) -> [UInt8] {
        readRawPayload(key)?.bytes ?? []
    }

    func readFPE2(_ key: String) -> Double {
        guard let payload = readRawPayload(key) else {
            return 0
        }

        if payload.type == fourCharCode("flt "), payload.bytes.count >= 4 {
            let bitPattern = UInt32(payload.bytes[0])
                | (UInt32(payload.bytes[1]) << 8)
                | (UInt32(payload.bytes[2]) << 16)
                | (UInt32(payload.bytes[3]) << 24)
            let value = Float(bitPattern: bitPattern)
            if value.isFinite, value >= 0 {
                return Double(value)
            }
        }

        guard payload.bytes.count >= 2 else {
            return 0
        }

        let fpe2 = ((UInt16(payload.bytes[0]) << 8) | UInt16(payload.bytes[1])) >> 2
        return Double(fpe2)
    }

    func readSP78(_ key: String) -> Double {
        guard let payload = readRawPayload(key) else {
            return 0
        }

        if payload.type == fourCharCode("flt "), payload.bytes.count >= 4 {
            let bitPattern = UInt32(payload.bytes[0])
                | (UInt32(payload.bytes[1]) << 8)
                | (UInt32(payload.bytes[2]) << 16)
                | (UInt32(payload.bytes[3]) << 24)
            let value = Float(bitPattern: bitPattern)
            if value.isFinite {
                return Double(value)
            }
        }

        guard payload.bytes.count >= 2 else {
            return 0
        }

        let raw = Int16(bitPattern: (UInt16(payload.bytes[0]) << 8) | UInt16(payload.bytes[1]))
        return Double(raw) / 256.0
    }

    func readUInt8(_ key: String) -> UInt8 {
        readRawPayload(key)?.bytes.first ?? 0
    }

    private func readRawPayload(_ key: String) -> RawKeyPayload? {
        guard key.count == 4 else {
            return nil
        }

        let keyCode = fourCharCode(key)
        guard let keyInfo = readKeyInfo(for: keyCode) else {
            return nil
        }

        let size = min(Int(keyInfo.dataSize), 32)
        guard size > 0 else {
            return nil
        }

        var readRequest = SMCParamStruct()
        readRequest.key = keyCode
        readRequest.data8 = kSMCReadKey
        readRequest.keyInfo = keyInfo

        let readResponse = callSMC(readRequest)
        guard readResponse.result == 0 else {
            return nil
        }

        let raw = tupleToArray(readResponse.bytes)
        return RawKeyPayload(bytes: Array(raw.prefix(size)), type: keyInfo.dataType)
    }

    private func readKeyInfo(for keyCode: UInt32) -> SMCKeyInfoData? {
        if let cached = keyInfoCache[keyCode], cached.dataSize > 0 {
            return cached
        }

        var request = SMCParamStruct()
        request.key = keyCode
        request.data8 = kSMCGetKeyInfo

        let response = callSMC(request)
        guard response.result == 0, response.keyInfo.dataSize > 0 else {
            return nil
        }

        keyInfoCache[keyCode] = response.keyInfo
        return response.keyInfo
    }

    private func fourCharCode(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for scalar in string.utf8 {
            result = (result << 8) | UInt32(scalar)
        }
        return result
    }

    private func tupleToArray(_ tuple: SMCBytesTuple) -> [UInt8] {
        withUnsafeBytes(of: tuple) { Array($0) }
    }
}
