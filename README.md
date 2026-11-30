# LibreNMS Optical Levels

`optics.py` displays receive (Rx) and transmit (Tx) optical power levels for Juniper interfaces monitored by LibreNMS. It uses only the Python standard library.

## Requirements

- Python 3
- A LibreNMS API token with permission to read devices, ports, and health sensors

## Setup

1. Copy `.env.example` to `.env`:

   ```powershell
   Copy-Item .env.example .env
   ```

2. Edit `.env` and set `LIBRENMS_TOKEN`. Set `LIBRENMS_URL` if your LibreNMS API uses a different address.

The script loads `.env` from its own directory. Environment variables already set in your shell take precedence. Keep `.env` private; it is excluded from Git.

## Usage

```powershell
python optics.py lhe-1505gm-m1
python optics.py 15
python optics.py gm
python optics.py gm --bad
```

The first argument can be an exact device `sysName`, a LibreNMS device ID, or a POP code such as `gm`. Add `--bad` to show only ports with warning or alarm readings.

## Configuration

```dotenv
LIBRENMS_URL=https://librenms.kkn.com.pk/api/v0
LIBRENMS_TOKEN=your_librenms_api_token
```

Do not commit `.env` or paste API tokens into issues or public discussions.
