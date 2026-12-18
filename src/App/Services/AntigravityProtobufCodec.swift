import Foundation

enum AntigravityProtobufError: LocalizedError, Equatable {
    case incompleteData
    case varintOverflow
    case offsetOverflow
    case unknownWireType(UInt8)
    case invalidBase64
    case missingField(String)

    var errorDescription: String? {
        switch self {
        case .incompleteData: return "Incomplete protobuf data"
        case .varintOverflow: return "Protobuf varint overflow"
        case .offsetOverflow: return "Protobuf offset overflow"
        case .unknownWireType(let wt): return "Unknown protobuf wire type: \(wt)"
        case .invalidBase64: return "Invalid base64 payload"
        case .missingField(let name): return "Missing protobuf field: \(name)"
        }
    }
}

/// Pure Swift Protobuf wire encoder/decoder matching Antigravity's `antigravityUnifiedStateSync`
/// Topic/Row format in `state.vscdb` (zero external dependencies).
enum AntigravityProtobufCodec {
    static func encodeVarint(_ value: UInt64) -> Data {
        var v = value
        var out = Data()
        while v >= 0x80 {
            out.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        out.append(UInt8(v))
        return out
    }

    static func readVarint(_ data: Data, offset: Int) throws -> (UInt64, Int) {
        var result: UInt64 = 0
        var shift: UInt32 = 0
        var pos = offset
        while true {
            guard pos < data.count else {
                throw AntigravityProtobufError.incompleteData
            }
            guard shift < 64 else {
                throw AntigravityProtobufError.varintOverflow
            }
            let byte = data[data.startIndex + pos]
            result |= UInt64(byte & 0x7F) << UInt64(shift)
            pos += 1
            if (byte & 0x80) == 0 {
                break
            }
            shift += 7
        }
        return (result, pos)
    }

    static func skipField(_ data: Data, offset: Int, wireType: UInt8) throws -> Int {
        let end: Int
        switch wireType {
        case 0:
            let (_, next) = try readVarint(data, offset: offset)
            end = next
        case 1:
            let (sum, ovf) = offset.addingReportingOverflow(8)
            if ovf { throw AntigravityProtobufError.offsetOverflow }
            end = sum
        case 2:
            let (len64, contentOffset) = try readVarint(data, offset: offset)
            guard len64 <= UInt64(Int.max) else { throw AntigravityProtobufError.offsetOverflow }
            let (sum, ovf) = contentOffset.addingReportingOverflow(Int(len64))
            if ovf { throw AntigravityProtobufError.offsetOverflow }
            end = sum
        case 5:
            let (sum, ovf) = offset.addingReportingOverflow(4)
            if ovf { throw AntigravityProtobufError.offsetOverflow }
            end = sum
        default:
            throw AntigravityProtobufError.unknownWireType(wireType)
        }
        guard end <= data.count else {
            throw AntigravityProtobufError.incompleteData
        }
        return end
    }

    static func encodeLenDelimField(_ fieldNum: UInt32, data: Data) -> Data {
        let tag = (UInt64(fieldNum) << 3) | 2
        var out = encodeVarint(tag)
        out.append(encodeVarint(UInt64(data.count)))
        out.append(data)
        return out
    }

    static func encodeStringField(_ fieldNum: UInt32, value: String) -> Data {
        encodeLenDelimField(fieldNum, data: Data(value.utf8))
    }

    static func encodeVarintField(_ fieldNum: UInt32, value: UInt64) -> Data {
        let tag = (UInt64(fieldNum) << 3) | 0
        var out = encodeVarint(tag)
        out.append(encodeVarint(value))
        return out
    }

    static func findField(_ data: Data, targetField: UInt32) throws -> Data? {
        var offset = 0
        while offset < data.count {
            guard let (tag, newOffset) = try? readVarint(data, offset: offset) else {
                break
            }
            let wireType = UInt8(tag & 7)
            let fieldNum = UInt32(tag >> 3)
            if fieldNum == targetField && wireType == 2 {
                let (len64, contentOffset) = try readVarint(data, offset: newOffset)
                guard len64 <= UInt64(Int.max) else { throw AntigravityProtobufError.offsetOverflow }
                let (end, ovf) = contentOffset.addingReportingOverflow(Int(len64))
                if ovf || end > data.count { throw AntigravityProtobufError.incompleteData }
                let startIdx = data.startIndex + contentOffset
                return Data(data[startIdx..<(data.startIndex + end)])
            }
            offset = try skipField(data, offset: newOffset, wireType: wireType)
        }
        return nil
    }

    static func findAllFields(_ data: Data, targetField: UInt32) throws -> [Data] {
        var results: [Data] = []
        var offset = 0
        while offset < data.count {
            guard let (tag, newOffset) = try? readVarint(data, offset: offset) else {
                break
            }
            let wireType = UInt8(tag & 7)
            let fieldNum = UInt32(tag >> 3)
            if fieldNum == targetField && wireType == 2 {
                let (len64, contentOffset) = try readVarint(data, offset: newOffset)
                guard len64 <= UInt64(Int.max) else { throw AntigravityProtobufError.offsetOverflow }
                let (end, ovf) = contentOffset.addingReportingOverflow(Int(len64))
                if ovf || end > data.count { throw AntigravityProtobufError.incompleteData }
                let startIdx = data.startIndex + contentOffset
                results.append(Data(data[startIdx..<(data.startIndex + end)]))
                offset = end
            } else {
                offset = try skipField(data, offset: newOffset, wireType: wireType)
            }
        }
        return results
    }

    /// Creates OAuthTokenInfo protobuf payload matching Antigravity's schema.
    static func createOAuthTokenInfo(
        accessToken: String,
        refreshToken: String,
        expirySeconds: Int64,
        isGcpTos: Bool,
        idToken: String?,
        email: String?
    ) -> Data {
        var effectiveGcpTos = isGcpTos
        if let email = email?.lowercased() {
            let personalSuffixes = ["@gmail.com", "@outlook.com", "@hotmail.com", "@qq.com", "@163.com"]
            if personalSuffixes.contains(where: { email.hasSuffix($0) }) && effectiveGcpTos {
                effectiveGcpTos = false
            }
        }

        var out = Data()
        out.append(encodeStringField(1, value: accessToken))
        out.append(encodeStringField(2, value: "Bearer"))
        out.append(encodeStringField(3, value: refreshToken))

        // Field 4: google.protobuf.Timestamp { seconds = 1, nanos = 2 }
        var ts = Data()
        ts.append(encodeVarintField(1, value: UInt64(max(0, expirySeconds))))
        ts.append(encodeVarintField(2, value: 0))
        out.append(encodeLenDelimField(4, data: ts))

        if let idToken, !idToken.isEmpty {
            out.append(encodeStringField(5, value: idToken))
        }
        if effectiveGcpTos {
            out.append(encodeVarintField(6, value: 1))
        }
        return out
    }

    static func createMinimalUserStatusPayload(email: String) -> Data {
        var out = Data()
        out.append(encodeStringField(3, value: email))
        out.append(encodeStringField(7, value: email))
        return out
    }

    static func createUnifiedTopicEntry(sentinelKey: String, payload: Data) -> Data {
        let row = encodeStringField(1, value: payload.base64EncodedString())
        var entry = Data()
        entry.append(encodeStringField(1, value: sentinelKey))
        entry.append(encodeLenDelimField(2, data: row))
        return encodeLenDelimField(1, data: entry)
    }

    static func createUnifiedRawTopicEntry(sentinelKey: String, rawPayload: Data) -> Data {
        let row = encodeLenDelimField(1, data: rawPayload)
        var entry = Data()
        entry.append(encodeStringField(1, value: sentinelKey))
        entry.append(encodeLenDelimField(2, data: row))
        return encodeLenDelimField(1, data: entry)
    }

    static func createUnifiedStateEntry(sentinelKey: String, payload: Data) -> String {
        createUnifiedTopicEntry(sentinelKey: sentinelKey, payload: payload).base64EncodedString()
    }

    private static func unifiedTopicEntryKey(_ entryData: Data) -> String? {
        var offset = 0
        while offset < entryData.count {
            guard let (tag, newOffset) = try? readVarint(entryData, offset: offset) else { return nil }
            let wireType = UInt8(tag & 7)
            let fieldNum = UInt32(tag >> 3)
            if fieldNum == 1 && wireType == 2 {
                guard let (len64, contentOffset) = try? readVarint(entryData, offset: newOffset),
                      len64 <= UInt64(Int.max),
                      contentOffset + Int(len64) <= entryData.count else {
                    return nil
                }
                let start = entryData.startIndex + contentOffset
                return String(data: entryData[start..<(start + Int(len64))], encoding: .utf8)
            }
            guard let next = try? skipField(entryData, offset: newOffset, wireType: wireType) else { return nil }
            offset = next
        }
        return nil
    }

    static func removeUnifiedTopicEntry(from data: Data, targetKey: String) throws -> Data {
        var result = Data()
        var offset = 0
        while offset < data.count {
            let startOffset = offset
            let (tag, newOffset) = try readVarint(data, offset: offset)
            let wireType = UInt8(tag & 7)
            let fieldNum = UInt32(tag >> 3)
            let nextOffset = try skipField(data, offset: newOffset, wireType: wireType)

            var shouldRemove = false
            if fieldNum == 1 && wireType == 2 {
                let (len64, contentOffset) = try readVarint(data, offset: newOffset)
                guard len64 <= UInt64(Int.max), contentOffset + Int(len64) <= data.count else {
                    throw AntigravityProtobufError.incompleteData
                }
                let entryStart = data.startIndex + contentOffset
                let entrySlice = Data(data[entryStart..<(entryStart + Int(len64))])
                if unifiedTopicEntryKey(entrySlice) == targetKey {
                    shouldRemove = true
                }
            }

            if !shouldRemove {
                result.append(data[(data.startIndex + startOffset)..<(data.startIndex + nextOffset)])
            }
            offset = nextOffset
        }
        return result
    }

    static func decodeUnifiedStateEntry(
        outerBase64: String,
        preferredKey: String? = nil
    ) throws -> (sentinelKey: String, payload: Data) {
        guard let outerBlob = Data(base64Encoded: outerBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AntigravityProtobufError.invalidBase64
        }
        if let decoded = try? decodeTopicRowPayload(outerBlob, preferredKey: preferredKey) {
            return decoded
        }
        return try decodeLegacyUnifiedStateEntry(outerBlob)
    }

    private static func decodeTopicRowPayload(
        _ topicBlob: Data,
        preferredKey: String?
    ) throws -> (String, Data) {
        let entries = try findAllFields(topicBlob, targetField: 1)
        guard !entries.isEmpty else {
            throw AntigravityProtobufError.missingField("Topic.data")
        }
        var firstValid: (String, Data)?
        for entry in entries {
            guard let keyBytes = try findField(entry, targetField: 1),
                  let sentinelKey = String(data: keyBytes, encoding: .utf8),
                  let rowBlob = try findField(entry, targetField: 2),
                  let encodedPayloadBytes = try findField(rowBlob, targetField: 1) else {
                continue
            }
            let payload: Data
            if let encodedStr = String(data: encodedPayloadBytes, encoding: .utf8),
               let decoded = Data(base64Encoded: encodedStr),
               !decoded.isEmpty {
                payload = decoded
            } else {
                payload = encodedPayloadBytes
            }
            if let pref = preferredKey, sentinelKey == pref {
                return (sentinelKey, payload)
            }
            if firstValid == nil {
                firstValid = (sentinelKey, payload)
            }
        }
        if let firstValid {
            return firstValid
        }
        throw AntigravityProtobufError.missingField("Topic.row.payload")
    }

    private static func decodeLegacyUnifiedStateEntry(_ outerBlob: Data) throws -> (String, Data) {
        guard let innerBlob = try findField(outerBlob, targetField: 1),
              let keyBytes = try findField(innerBlob, targetField: 1),
              let sentinelKey = String(data: keyBytes, encoding: .utf8),
              let rawPayload = try findField(innerBlob, targetField: 2) else {
            throw AntigravityProtobufError.missingField("legacyUnifiedStateEntry")
        }
        if let asText = String(data: rawPayload, encoding: .utf8),
           !asText.isEmpty,
           asText.count % 4 == 0,
           let decoded = Data(base64Encoded: asText),
           !decoded.isEmpty {
            return (sentinelKey, decoded)
        }
        return (sentinelKey, rawPayload)
    }
}
