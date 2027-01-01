# ADR 0002: Build the EF models before the integration tests run in parallel

**Status:** Accepted
**Date:** 2027-01-01
**Ticket:** DEMO-26
**Author:** Craig Hunt

## Context

The integration suite failed intermittently under load. The ticket blamed the
Postgres readiness check. Reproduction found two other causes.

**A race inside EF Core.** One run failed with "The model must be finalized".
In EF Core 10.0.12, `GetRelationalModel` looks for the finished model, then for
the factory that builds it. Another thread can publish the model and remove the
factory between those two reads, and the first thread throws. Four test classes
start at once on a cold model, so the suite can hit it. Calling that method from
12 threads threw 372 times in 998,558 cold rounds and never in 766,663 rounds
with the model already built.

**A port collision on Docker Desktop with WSL.** This one produced the
`Connection refused` errors. Docker Desktop chose host ports of 49152 and up,
and WSL draws outbound ports from 32768 to 60999. When a WSL connection had just
used the chosen port, WSL never opened it for the container, and Docker still
reported success. Forcing the collision refused 6 of 6 connections; free ports
accepted 3 of 3. The unchanged suite, under CPU load:

| Extra load | Runs failed by a collision |
|---|---|
| None | 0 of 30 |
| About 4,000 recently closed connections | 6 of 20 |
| The same, with ports kept below 49152 | 0 of 20 |

The readiness check works. It probes over TCP, and the image's temporary first
server does not listen on TCP.

## Decision

`PostgresFixture` builds both EF models, runtime and design-time, under a lock
before it applies the migrations.

The repository does nothing about the port collision. It belongs to one
workstation setup, and the standard should not carry code for it.

## Consequences

- No test class reaches EF while another still builds a model.
- The fixed suite passed 30 of 30 runs under CPU load. The loop above, not that
  count, shows the race is closed, because the race failed only one earlier run.
- The suite can still fail with `Connection refused` on Docker Desktop with WSL
  while other programs open many connections. Keeping the WSL outbound range
  below 49152 (`net.ipv4.ip_local_port_range`) avoids it.
- No automated test covers the race. A loop built to trigger it threw about once
  in 2,700 rounds.

## Alternatives considered

- **Wait for a query to succeed, or retry the first connection.** Neither helps:
  a port that lost the collision still refused connections two minutes later.
- **Fixed low host ports for Postgres.** Two of the six failures hit the
  Testcontainers cleanup container, whose port the fixture does not choose.
- **Run the test classes one at a time.** Avoids the race but slows every run.
