# Security policy

## Reporting a vulnerability

Please report security issues **privately** — not in a public issue or pull
request, so the problem isn't disclosed before there's a fix.

Use GitHub's private vulnerability reporting: open the repository's **Security**
tab and choose **Report a vulnerability**. That opens a private advisory with
the maintainers. (If the button isn't available, the feature may need enabling
under *Settings → Code security* first.)

Please include:

- what the issue is and the impact you expect,
- how to reproduce it (a request, config snippet, or short script is ideal),
- the version or commit you tested.

You'll get an acknowledgement once a maintainer sees the report, and we'll
coordinate disclosure once a fix is ready.

## Scope

This project emulates the Bose cloud endpoints on AWS Lambda or a host on your
network, and is **unauthenticated** by design:

- the marge / bmx / orion endpoints, including the public Lambda function URL,
  are intentionally reachable without authentication;
- the speaker is configured to reach the bridge over plain HTTP.

Reports about these documented trade-offs are welcome as hardening suggestions,
but they are known and intentional.
