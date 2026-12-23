import Foundation

extension CloudflareAPI {

    /// Zone 分析：总量/趋势走 httpRequests1dGroups（或 24h 小时维度），
    /// 状态码/国家/路径/缓存状态走 httpRequestsAdaptiveGroups。
    /// 免费版 adaptive 单次窗口有限，整段失败时降级为最近 24 小时并注明。
    func fetchZoneAnalytics(zoneID: String, days: Int) async throws -> CFZoneAnalytics {
        let end = Date()
        let start = end.addingTimeInterval(-Double(days) * 24 * 3600)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = Calendar(identifier: .gregorian)
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormatter.dateFormat = "yyyy-MM-dd"

        var analytics = CFZoneAnalytics()

        if days <= 1 {
            let query = """
            query($zoneTag: String!, $start: Time!, $end: Time!) {
              viewer { zones(filter: {zoneTag: $zoneTag}) {
                httpRequestsAdaptiveGroups(limit: 1000, orderBy: [datetimeHour_ASC], filter: {
                  datetime_geq: $start, datetime_lt: $end
                }) {
                  count
                  dimensions { datetimeHour cacheStatus }
                  sum { edgeResponseBytes visits }
                }
              } }
            }
            """
            let rows = try await graphQLZoneRows(
                query: query,
                variables: [
                    "zoneTag": zoneID,
                    "start": formatter.string(from: start),
                    "end": formatter.string(from: end)
                ],
                dataset: "httpRequestsAdaptiveGroups"
            )
            var byHour: [String: (requests: Double, bytes: Double)] = [:]
            var cached: Double = 0
            for row in rows {
                let count = Self.analyticsDouble(row["count"])
                let sum = row["sum"] as? [String: Any] ?? [:]
                let bytes = Self.analyticsDouble(sum["edgeResponseBytes"])
                analytics.requests += count
                analytics.bytes += bytes
                analytics.pageViews += Self.analyticsDouble(sum["visits"])
                let dimensions = row["dimensions"] as? [String: Any] ?? [:]
                if (dimensions["cacheStatus"] as? String) == "hit" {
                    cached += count
                }
                let hour = dimensions["datetimeHour"] as? String ?? ""
                let label = hour.count >= 13 ? String(hour.suffix(9).prefix(5)) : hour
                var bucket = byHour[label] ?? (0, 0)
                bucket.requests += count
                bucket.bytes += bytes
                byHour[label] = bucket
            }
            analytics.cachedRequests = cached
            analytics.trend = byHour.keys.sorted().map {
                CFAnalyticsPoint(label: $0, requests: byHour[$0]?.requests ?? 0, bytes: byHour[$0]?.bytes ?? 0)
            }
        } else {
            let query = """
            query($zoneTag: String!, $start: Date!, $end: Date!) {
              viewer { zones(filter: {zoneTag: $zoneTag}) {
                httpRequests1dGroups(limit: 100, orderBy: [date_ASC], filter: {
                  date_geq: $start, date_lt: $end
                }) {
                  dimensions { date }
                  sum { requests bytes cachedRequests cachedBytes threats pageViews }
                  uniq { uniques }
                }
              } }
            }
            """
            let rows = try await graphQLZoneRows(
                query: query,
                variables: [
                    "zoneTag": zoneID,
                    "start": dateFormatter.string(from: start),
                    "end": dateFormatter.string(from: end.addingTimeInterval(24 * 3600))
                ],
                dataset: "httpRequests1dGroups"
            )
            for row in rows {
                let sum = row["sum"] as? [String: Any] ?? [:]
                let requests = Self.analyticsDouble(sum["requests"])
                let bytes = Self.analyticsDouble(sum["bytes"])
                analytics.requests += requests
                analytics.bytes += bytes
                analytics.cachedRequests += Self.analyticsDouble(sum["cachedRequests"])
                analytics.cachedBytes += Self.analyticsDouble(sum["cachedBytes"])
                analytics.threats += Self.analyticsDouble(sum["threats"])
                analytics.pageViews += Self.analyticsDouble(sum["pageViews"])
                let uniq = row["uniq"] as? [String: Any] ?? [:]
                analytics.uniques += Self.analyticsDouble(uniq["uniques"])
                let dimensions = row["dimensions"] as? [String: Any] ?? [:]
                let date = dimensions["date"] as? String ?? ""
                analytics.trend.append(CFAnalyticsPoint(
                    label: date.count >= 10 ? String(date.suffix(5)) : date,
                    requests: requests,
                    bytes: bytes
                ))
            }
        }

        // 明细维度：先试整段，失败降级最近 24 小时。
        do {
            let breakdown = try await fetchAnalyticsBreakdown(zoneID: zoneID, start: start, end: end)
            analytics.statuses = breakdown.statuses
            analytics.countries = breakdown.countries
            analytics.paths = breakdown.paths
            analytics.cacheStatuses = breakdown.cacheStatuses
            if days > 1 {
                analytics.breakdownNote = "明细为所选时段汇总（受套餐采样与保留期影响）"
            }
        } catch {
            if days > 1 {
                let dayStart = end.addingTimeInterval(-24 * 3600)
                if let breakdown = try? await fetchAnalyticsBreakdown(
                    zoneID: zoneID, start: dayStart, end: end
                ) {
                    analytics.statuses = breakdown.statuses
                    analytics.countries = breakdown.countries
                    analytics.paths = breakdown.paths
                    analytics.cacheStatuses = breakdown.cacheStatuses
                    analytics.breakdownNote = "当前套餐明细窗口有限，状态码/国家/路径为最近 24 小时；总量与趋势仍为所选时段"
                } else {
                    analytics.breakdownNote = "明细读取失败：\(error.localizedDescription)。需要 Zone Analytics:Read 权限"
                }
            } else {
                analytics.breakdownNote = "明细读取失败：\(error.localizedDescription)。需要 Zone Analytics:Read 权限"
            }
        }
        return analytics
    }

    private struct AnalyticsBreakdown {
        var statuses: [CFAnalyticsBreakdownItem] = []
        var countries: [CFAnalyticsBreakdownItem] = []
        var paths: [CFAnalyticsBreakdownItem] = []
        var cacheStatuses: [CFAnalyticsBreakdownItem] = []
    }

    private func fetchAnalyticsBreakdown(
        zoneID: String,
        start: Date,
        end: Date
    ) async throws -> AnalyticsBreakdown {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let query = """
        query($zoneTag: String!, $start: Time!, $end: Time!) {
          viewer { zones(filter: {zoneTag: $zoneTag}) {
            byStatus: httpRequestsAdaptiveGroups(limit: 100, orderBy: [count_DESC], filter: {
              datetime_geq: $start, datetime_lt: $end
            }) {
              count
              dimensions { edgeResponseStatus }
              sum { edgeResponseBytes }
            }
            byCountry: httpRequestsAdaptiveGroups(limit: 100, orderBy: [count_DESC], filter: {
              datetime_geq: $start, datetime_lt: $end
            }) {
              count
              dimensions { clientCountryName }
              sum { edgeResponseBytes }
            }
            byPath: httpRequestsAdaptiveGroups(limit: 100, orderBy: [count_DESC], filter: {
              datetime_geq: $start, datetime_lt: $end
            }) {
              count
              dimensions { clientRequestPath }
              sum { edgeResponseBytes }
            }
            byCache: httpRequestsAdaptiveGroups(limit: 100, orderBy: [count_DESC], filter: {
              datetime_geq: $start, datetime_lt: $end
            }) {
              count
              dimensions { cacheStatus }
              sum { edgeResponseBytes }
            }
          } }
        }
        """
        let variables = [
            "zoneTag": zoneID,
            "start": formatter.string(from: start),
            "end": formatter.string(from: end)
        ]
        let root = try await performGraphQLBatch4(query: query, variables: variables)
        func items(_ alias: String, dimension: String) -> [CFAnalyticsBreakdownItem] {
            let rows = Self.graphQLZoneDataset(root, dataset: alias)
            var merged: [String: (count: Double, bytes: Double)] = [:]
            for row in rows {
                let dimensions = row["dimensions"] as? [String: Any] ?? [:]
                var label = "未知"
                if let text = dimensions[dimension] as? String, !text.isEmpty {
                    label = text
                } else if let number = dimensions[dimension] as? NSNumber {
                    label = String(number.intValue)
                }
                let sum = row["sum"] as? [String: Any] ?? [:]
                var bucket = merged[label] ?? (0, 0)
                bucket.count += Self.analyticsDouble(row["count"])
                bucket.bytes += Self.analyticsDouble(sum["edgeResponseBytes"])
                merged[label] = bucket
            }
            return merged.map {
                CFAnalyticsBreakdownItem(label: $0.key, count: $0.value.count, bytes: $0.value.bytes)
            }
            .sorted { $0.count > $1.count }
            .prefix(15)
            .map { $0 }
        }
        return AnalyticsBreakdown(
            statuses: items("byStatus", dimension: "edgeResponseStatus"),
            countries: items("byCountry", dimension: "clientCountryName"),
            paths: items("byPath", dimension: "clientRequestPath"),
            cacheStatuses: items("byCache", dimension: "cacheStatus")
        )
    }

    private func graphQLZoneRows(
        query: String,
        variables: [String: String],
        dataset: String
    ) async throws -> [[String: Any]] {
        let root = try await performGraphQLBatch4(query: query, variables: variables)
        return Self.graphQLZoneDataset(root, dataset: dataset)
    }

    private func performGraphQLBatch4(
        query: String,
        variables: [String: String]
    ) async throws -> [String: Any] {
        let request = try makeRequest(
            path: "/graphql",
            method: "POST",
            body: CFGraphQLRequest(query: query, variables: variables)
        )
        let data = try await perform(request)
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            throw CFServiceError.decode("GraphQL 返回不是有效 JSON")
        }
        if let errors = root["errors"] as? [[String: Any]], !errors.isEmpty {
            let messages = errors.compactMap { $0["message"] as? String }
            throw CFServiceError.cloudflare(
                messages.isEmpty
                    ? ["GraphQL 查询失败，请检查 Zone Analytics:Read 权限与套餐保留期"]
                    : messages
            )
        }
        return root
    }

    private static func graphQLZoneDataset(
        _ root: [String: Any],
        dataset: String
    ) -> [[String: Any]] {
        guard let data = root["data"] as? [String: Any],
              let viewer = data["viewer"] as? [String: Any],
              let zones = viewer["zones"] as? [[String: Any]],
              let zone = zones.first,
              let rows = zone[dataset] as? [[String: Any]] else {
            return []
        }
        return rows
    }

    private static func analyticsDouble(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) ?? 0 }
        return 0
    }
}
