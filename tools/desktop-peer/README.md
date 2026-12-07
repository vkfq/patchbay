# Desktop peer

The other end of the M1.5 network spike, for testing PB Lab's Network Lab
without a second iPhone. Speaks the same wire protocol as
`PBInfrastructure/Wire` (see `WireProtocol.swift`).

## Setup (once)

```powershell
cd tools\desktop-peer
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt
```

## Use

The PC and the iPhone must be on the same Wi-Fi. The first time, Windows
asks whether Python may use the network: allow **private networks**.

```powershell
.venv\Scripts\python patchbay_peer.py serve                 # visible; receives into .\received
.venv\Scripts\python patchbay_peer.py list                  # devices nearby
.venv\Scripts\python patchbay_peer.py send C:\path\file.zip # to the first device found
```

`--name "My PC"` changes the name the iPhone shows. Every transfer is
checked end to end with SHA-256.
