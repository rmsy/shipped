// BackendClient.swift
import Foundation

/// Where the Cloudflare Worker answers. The calls themselves are
/// `WorkerClient`'s, in SharedKit.
public enum BackendClient {
    public static let baseURL = URL(string: "https://shipped.rmsy.workers.dev")!
}
