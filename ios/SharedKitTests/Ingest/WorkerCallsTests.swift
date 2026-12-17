// WorkerCallsTests.swift
import XCTest
@testable import SharedKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The log and device state calls: what they send and how an answer is read.
final class WorkerCallsTests: XCTestCase {
    private let base = URL(string: "https://worker.invalid")
    private let key = LinkKey(rawValue: String(repeating: "a", count: 43))
    private let other = LinkKey(rawValue: String(repeating: "b", count: 43))

    private func client() throws -> WorkerClient {
        WorkerClient(baseURL: try XCTUnwrap(base))
    }

    private func keys() throws -> [LinkKey] {
        [try XCTUnwrap(key), try XCTUnwrap(other)]
    }

    func testTheLogAsksSinceInWholeSecondsWithTheKeysInTheHeader() throws {
        let request = try client().logRequest(since: Date(timeIntervalSince1970: 1_797_350_531.75), linkKeys: keys())
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/log?since=1797350531")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Shipped-Link-Keys"),
                       "\(String(repeating: "a", count: 43)),\(String(repeating: "b", count: 43))")
    }

    func testTheLogWithoutSinceAsksForAllSevenDays() throws {
        let request = try client().logRequest(since: nil, linkKeys: keys())
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/log")
    }

    func testTheDeviceStateIsPutAsTheContractsBody() throws {
        let state = DeviceStateRequest(deviceId: UUID(), pushMode: .bigMoments, commitsLeft: 2)
        let request = try client().stateRequest(state, linkKeys: keys())
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.absoluteString, "https://worker.invalid/device/state")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try ContractCoding.decoder().decode(DeviceStateRequest.self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, state)
        let json = try XCTUnwrap(String(data: XCTUnwrap(request.httpBody), encoding: .utf8))
        XCTAssertFalse(json.contains("goalMetUntil"), "a field with no value is left out")
    }

    // MARK: Answers

    private func response(_ status: Int) throws -> URLResponse {
        try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(base), statusCode: status, httpVersion: nil, headerFields: nil))
    }

    func testA2xxAnswerGivesItsBody() throws {
        let data = Data("{}".utf8)
        XCTAssertEqual(try WorkerClient.answer(data, response(204)), data)
    }

    func testAnErrorAnswerCarriesTheWorkersErrorBody() throws {
        let data = Data(#"{"code":"badLinkKey","message":"unknown key"}"#.utf8)
        XCTAssertThrowsError(try WorkerClient.answer(data, response(401))) { error in
            XCTAssertEqual(error as? WorkerError,
                           .worker(ErrorBody(code: .badLinkKey, message: "unknown key"), status: 401))
        }
    }

    func testAnErrorAnswerWithoutABodyIsInternal() throws {
        XCTAssertThrowsError(try WorkerClient.answer(Data("Bad gateway".utf8), response(502))) { error in
            XCTAssertEqual(error as? WorkerError, .worker(ErrorBody(code: .internal), status: 502))
        }
    }
}
