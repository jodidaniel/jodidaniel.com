# Weekly Chrome PDF saves

The daily `pdf-archive` job (cms-platform `docs/MEDIA-ARCHIVE.md`) saves a
private PDF of each new `_media` item, but a GitHub runner gets turned away by
bot walls and sign-ins, and after three tries the item is "stopped". This job
runs on Adam's laptop once a week and saves those items through **his own
Chrome**, which usually gets through.

| What | Where |
|---|---|
| Schedule | Windows Task Scheduler, "jodidaniel.com weekly Chrome PDF saves", Mondays 10:00 US Eastern (`register-task.ps1`) |
| Runner | `run.sh`, installed as `~/.local/bin/jodidaniel-chrome-pdf` in WSL |
| Session | `claude -p --chrome`, model `claude-sonnet-5-6`, prompt `PROMPT.md`; it may run only `chrome-pdf` (this folder's `chrome_pdf.py`) and the Claude in Chrome tools |
| Upload login | AWS profile `media-archive-uploader`: IAM user `jodidaniel-com-media-archive-uploader`, which can only add new files under `media-pdfs/` |
| Result | one `cms/media/chrome-pdf-<date>` pull request labeled `cms/ready` (merges itself), and a summary email to Adam |

## What one run does

1. Lists stopped items that still have no `pdf_archive_file` (at most 10).
2. Opens each link in a new Chrome tab. It saves the work's own PDF when the
   page offers one, otherwise an HTML snapshot that `chrome_pdf.py render`
   turns into a PDF with a provenance block. A dead link or a blocked page
   falls back to an Internet Archive capture; for Talks & Panels only one
   taken on or before the event date.
3. `chrome_pdf.py check` refuses a copy that is not a complete PDF, has under
   800 characters of text, shows bot-check, sign-in, paywall or not-found
   wording near the top, or neither names Jodi nor carries 60% of the title's
   words (Talks & Panels must name her).
4. Uploads create-only (`If-None-Match: *`, never an overwrite), then writes
   `pdf_archive_file` and `pdf_public: false` into the item. The daily job
   leaves an item with a file name alone.
5. Opens one pull request and emails Adam what was saved and what he needs to
   save by hand.

**Limits:** the laptop must be on and Adam signed in, with Chrome open and the
Claude extension connected. It never solves a CAPTCHA, signs in or pays; those
items are in the email. Paywalls open only where Chrome is already signed in.

## Setup (once)

1. Redeploy the bootstrap stack after the platform release that has the
   uploader user (`bash infrastructure/bootstrap/deploy.sh`; this wrapper sets
   `MEDIA_ARCHIVE_UPLOADER=true`).
2. In WSL, signed in to AWS as an admin, make the uploader's key and store it
   in the profile without printing it:

   ```sh
   aws iam create-access-key --user-name jodidaniel-com-media-archive-uploader \
     --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text |
   { read -r id secret
     aws configure set aws_access_key_id "$id" --profile media-archive-uploader
     aws configure set aws_secret_access_key "$secret" --profile media-archive-uploader; }
   aws configure set region us-east-1 --profile media-archive-uploader
   ```

3. Put the summary email's addresses in `~/.config/chrome-pdf-capture/alert.env`
   in WSL, as `ALERT_FROM=...` and `ALERT_TO=...` lines (the From address must
   be a Fastmail sending identity). They never go in this repo.
4. Install the runner: `install -D -m 755 scripts/chrome-pdf-capture/run.sh ~/.local/bin/jodidaniel-chrome-pdf`.
5. From PowerShell: `powershell -ExecutionPolicy Bypass -File scripts\chrome-pdf-capture\register-task.ps1`.

Logs: `~/.cache/chrome-pdf-capture/logs/` in WSL. To run it now:
`~/.local/bin/jodidaniel-chrome-pdf`. To stop it: disable the task in Task
Scheduler.

The PDF bytes never enter this repo (it is public); only the file name does.
