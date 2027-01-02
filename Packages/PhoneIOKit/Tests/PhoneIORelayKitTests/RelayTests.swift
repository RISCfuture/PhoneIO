import Foundation
import HTTPTypes
import HummingbirdTesting
import NIOCore
import PhoneIORelayKit
import PhoneIORelayProtocol
import Testing

@Suite
struct `Grants` {
  private static let day: TimeInterval = 24 * 60 * 60

  private let now = RelayFixture.now
  private let sealer = GrantSealer(key: Data(repeating: 1, count: GrantSealer.keyByteCount))

  @Test
  func `opens what it sealed until the lifetime is over`() throws {
    let grant = try sealer.seal(RelayFixture.phone, at: now)

    #expect(try sealer.open(grant.sealed, at: now) == RelayFixture.phone)
    #expect(throws: GrantError.expired) {
      try sealer.open(grant.sealed, at: now.addingTimeInterval(RelayGrant.lifetime))
    }
  }

  @Test
  func `turns down a grant that was altered or sealed with another key`() throws {
    let grant = try sealer.seal(RelayFixture.phone, at: now)
    let altered = String(grant.sealed.dropLast(4)) + "AAAA"
    let stranger = GrantSealer(key: Data(repeating: 2, count: GrantSealer.keyByteCount))

    #expect(throws: GrantError.unreadable) { try sealer.open(altered, at: now) }
    #expect(throws: GrantError.unreadable) { try stranger.open(grant.sealed, at: now) }
  }

  @Test
  func `opens a grant sealed with a retired key`() throws {
    let grant = try sealer.seal(RelayFixture.phone, at: now)
    let successor = GrantSealer(
      key: Data(repeating: 2, count: GrantSealer.keyByteCount),
      retiredKeys: [Data(repeating: 1, count: GrantSealer.keyByteCount)]
    )

    #expect(try successor.open(grant.sealed, at: now) == RelayFixture.phone)
  }

  @Test
  func `is replaced by the phone well before it expires, and not the moment it is issued`() throws {
    let grant = try sealer.seal(RelayFixture.phone, at: now)

    #expect(!grant.isDueForRenewal(at: now.addingTimeInterval(Self.day / 2)))
    #expect(grant.isDueForRenewal(at: now.addingTimeInterval(2 * Self.day)))
  }
}

@Suite
struct `Rate limits` {
  @Test
  func `admits a caller's share in each window, and no more`() async {
    let limiter = RateLimiter(limit: 2, window: 60)
    let start = RelayFixture.now

    #expect(await limiter.admits("a", at: start))
    #expect(await limiter.admits("a", at: start))
    #expect(await !limiter.admits("a", at: start.addingTimeInterval(59)))
    #expect(await limiter.admits("b", at: start))
    #expect(await limiter.admits("a", at: start.addingTimeInterval(60)))
  }

  @Test
  func `admits callers that share a place to one share between them`() async {
    let limiter = RateLimiter(limit: 2, window: 60, placeCount: 1)
    let start = RelayFixture.now

    #expect(await limiter.admits("a", at: start))
    #expect(await limiter.admits("b", at: start))
    #expect(await !limiter.admits("c", at: start))
    await limiter.uncount("b", countedAt: start)
    #expect(await limiter.admits("c", at: start))
  }
}

@Suite
struct `Relay requests` {
  @Test
  func `rings and notifies the phone a grant was sealed for`() async throws {
    let fixture = RelayFixture()

    try await fixture.exchange { relay in
      let grant = try await relay.post(Relay.registrationsPath, RelayFixture.phone)
        .decoded(as: RelayGrant.self)
      let ring = try await relay.post(Relay.ringsPath, fixture.ring(with: grant.sealed))
      let notice = try await relay.post(
        Relay.noticesPath,
        RelayNotice(
          grant: grant.sealed,
          title: "PhoneIO",
          body: "A session needs you.",
          session: "claude:1",
          offersCallBack: true
        )
      )
      #expect(ring.status == .ok)
      #expect(notice.status == .ok)
    }

    #expect(await fixture.apple.rings == [.init(token: "0a1b2c", environment: .development)])
    #expect(await fixture.apple.notices == [.init(token: "3d4e5f", environment: .development)])
  }

  @Test
  func `rings a watch as the watch its grant was sealed for`() async throws {
    let fixture = RelayFixture()
    let watch = RelayRegistration(
      pushToken: "77aa",
      alertToken: nil,
      environment: .production,
      device: .watch
    )

    try await fixture.exchange { relay in
      let grant = try await relay.post(Relay.registrationsPath, watch).decoded(as: RelayGrant.self)
      _ = try await relay.post(Relay.ringsPath, fixture.ring(with: grant.sealed))
    }

    #expect(
      await fixture.apple.rings == [.init(token: "77aa", environment: .production, device: .watch)]
    )
  }

  @Test
  func `turns away a ring whose grant it did not seal, or that has expired`() async throws {
    let fixture = RelayFixture()
    let expired = try fixture.grant(sealedAgo: RelayGrant.lifetime)

    try await fixture.exchange { relay in
      for grant in ["not a grant", expired] {
        let answer = try await relay.post(Relay.ringsPath, fixture.ring(with: grant))
        #expect(answer.status == .unauthorized)
      }
    }

    #expect(await fixture.apple.rings.isEmpty)
  }

  @Test
  func `gives whoever uses a grant nothing to outlast it with`() async throws {
    let fixture = RelayFixture()
    let grant = try fixture.grant(sealedAgo: RelayGrant.lifetime - 60)

    let answer = try await fixture.exchange { relay in
      try await relay.post(Relay.ringsPath, fixture.ring(with: grant))
    }

    #expect(answer.status == .ok)
    #expect(answer.body.readableBytes == 0)
  }

  @Test
  func `says the phone is gone when Apple no longer serves its token`() async throws {
    let fixture = RelayFixture(ringsPerHour: 1, ringsPerNetworkPerHour: 2)
    await fixture.apple.refuse(with: .phoneGone)
    let grant = try fixture.grant()

    let statuses = try await fixture.exchange { relay in
      var statuses: [HTTPResponse.Status] = []
      for _ in 1...3 {
        statuses.append(try await relay.post(Relay.ringsPath, fixture.ring(with: grant)).status)
      }
      return statuses
    }

    #expect(statuses == [.gone, .gone, .tooManyRequests])
  }

  @Test
  func `stops ringing a phone that has had its share, whichever grant asks`() async throws {
    let fixture = RelayFixture(ringsPerHour: 2)
    let sameTokenRegisteredAnotherWay = RelayRegistration(
      pushToken: RelayFixture.phone.pushToken?.uppercased(),
      alertToken: "777777",
      environment: .development
    )
    let grants = [
      try fixture.grant(),
      try fixture.grant(sealedAgo: 60),
      try fixture.grant(for: sameTokenRegisteredAnotherWay)
    ]

    let statuses = try await fixture.exchange { relay in
      var statuses: [HTTPResponse.Status] = []
      for grant in grants {
        statuses.append(try await relay.post(Relay.ringsPath, fixture.ring(with: grant)).status)
      }
      return statuses
    }

    #expect(statuses == [.ok, .ok, .tooManyRequests])
  }

  @Test
  func `counts registrations from one IPv6 network together`() async throws {
    let fixture = RelayFixture(registrationsPerHour: 1)

    let statuses = try await fixture.exchange { relay in
      var statuses: [HTTPResponse.Status] = []
      for address in ["2001:db8:1:2::1", "2001:DB8:1:2:ffff::9", "2001:db8:1:3::1"] {
        statuses.append(
          try await relay.post(Relay.registrationsPath, RelayFixture.phone, from: address).status
        )
      }
      return statuses
    }

    #expect(statuses == [.ok, .tooManyRequests, .ok])
  }

  @Test
  func `lets no client name its own network when no proxy is trusted`() async throws {
    let fixture = RelayFixture(registrationsPerHour: 1, trustsProxy: false)

    let statuses = try await fixture.exchange { relay in
      var statuses: [HTTPResponse.Status] = []
      for address in ["192.0.2.1", "192.0.2.2"] {
        statuses.append(
          try await relay.post(Relay.registrationsPath, RelayFixture.phone, from: address).status
        )
      }
      return statuses
    }

    #expect(statuses == [.ok, .tooManyRequests])
  }

  @Test
  func `refuses to seal what could not be a push token`() async throws {
    let fixture = RelayFixture()
    let registration = RelayRegistration(
      pushToken: "not hexadecimal",
      alertToken: nil,
      environment: .production
    )

    let status = try await fixture.exchange { relay in
      try await relay.post(Relay.registrationsPath, registration).status
    }

    #expect(status == .badRequest)
  }
}
