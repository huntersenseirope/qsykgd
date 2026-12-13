Security Policy for Market Makers Nightmare EA
1. Purpose
This Security Policy defines the controls and measures to protect the EA, trading data, and related infrastructure from unauthorized access, misuse, and compromise.

2. Scope
Applies to:

the EA source code (.mq5)
deployment environments (MT5 terminal, VPS, or local PC)
trading account credentials
configuration files and logs
any supporting infrastructure, including remote access and backup storage
3. Access Control
Only authorized users may access the EA source code and trading environment.
Use strong, unique passwords for broker accounts and any remote desktop/VPS access.
Enable multi-factor authentication (MFA) wherever supported.
Restrict access to the MT5 account to one machine or host whenever possible.
4. Code Protection
Keep source code in a secure version control repository with access controls.
Avoid sharing compiled builds or source code publicly unless explicitly authorized.
Do not hardcode credentials, API keys, or private data in the EA source.
5. Deployment Security
Use a trusted Windows host or VPS with up-to-date security patches.
Install only necessary software and disable unused services.
Use firewall rules to restrict inbound access to remote desktop or MT5 traffic.
Regularly scan the host for malware and unauthorized software.
6. Data Security
Securely store any configuration files and logs.
Avoid keeping sensitive trading account details in plain text.
Back up important EA configurations and trade records to a safe location.
7. Network Security
Use a secure network connection when accessing the trading environment.
Avoid public Wi-Fi for account management or EA deployment.
If possible, use VPN or other encrypted tunnels for remote access.
8. Change Management
Document and review changes to EA code before deployment.
Test updates in a demo or controlled environment first.
Keep a change log for security-related modifications.
9. Incident Response
Monitor the EA and host for unusual behavior or unauthorized access.
If a security incident occurs, revoke compromised credentials immediately.
Restore from a known-good backup if unauthorized changes are detected.
10. Compliance
Follow broker and platform rules about EA usage and account security.
Ensure third-party services used for hosting or version control meet basic security standards.
This policy is intended to protect the EA and related trading assets from unauthorized access, misuse, and operational risk.
