import PBDomain

// Infrastructure layer: networking, discovery, security, persistence and
// file system. Never drives animation.
//
// M1.5 network spike: Wire/ (protocol, channel, file transfer) and
// Discovery/ (Bonjour advertising and browsing). Plain TCP for now;
// encryption and pairing arrive with the security work in M3.
