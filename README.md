# aws-domain-email

Email at your own domain on AWS for about 50 cents a month. Mail comes in through Amazon SES and lands in your Gmail. You reply from Gmail and it goes out as your domain. Everything is Terraform.

Full walkthrough: [Build Your Own Custom Domain Email on AWS with Gmail](https://stratajen.net/blog/aws-domain-email.html)

## How it works

**Getting mail**

1. Your domain's MX record sends mail to SES.
2. An SES receipt rule matches your address and scans it for spam and viruses.
3. SES saves the raw email to S3, then runs a Lambda.
4. The Lambda rewrites From to your domain, keeps the real sender in Reply-To, and forwards it to Gmail.

**Sending mail**

1. Gmail "Send mail as" sends through the SES SMTP endpoint.
2. SES signs it with DKIM for your domain.
3. People see your domain address, not your Gmail.

## What this creates

| Piece | What it does |
| --- | --- |
| Route 53 records | MX, DKIM, SPF, and DMARC for your domain |
| SES identities | Your domain, plus your Gmail while you're in the sandbox |
| S3 bucket | Holds raw incoming mail, deleted after 90 days |
| Lambda | Forwards each email to Gmail |
| SES receipt rule | Sends mail for your address to S3, then the Lambda |
| IAM user | The SMTP login Gmail uses to send as your domain |

## Before you start

- An AWS account you can use from the AWS CLI with admin access
- A domain with a **public hosted zone in Route 53**, in that same account
- A Gmail account to forward to
- Terraform 1.10 or newer
- **A budget alert.** In the AWS console, search for Budgets, then Create budget, Use a template, Monthly cost budget. Set something like $10.

New to AWS? [AWS Skill Builder](https://skillbuilder.aws) has free training.

## Preflight checks

**No MX record yet.** If your domain already gets email somewhere, this would take it over.

```bash
dig MX YOUR_DOMAIN +short                      # Mac or Linux
Resolve-DnsName YOUR_DOMAIN -Type MX           # Windows PowerShell
```

Nothing back, or just an SOA line, means you're good.

**No active receipt rule set.** Only one can be active per region.

```bash
aws ses describe-active-receipt-rule-set --region YOUR_REGION
```

No output means you're good.

## Deploy

```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars with your values

terraform init
terraform plan
terraform apply
```

Read the plan before you type `yes`. It should say **30 to add, 0 to change, 0 to destroy**.

## After you apply

1. **Verify your Gmail.** Click the link in the email from Amazon Web Services.
2. **Check that your domain verified.** Both should say `SUCCESS`. Give DNS up to an hour.
   ```bash
   aws sesv2 get-email-identity --email-identity YOUR_DOMAIN --region YOUR_REGION --query "{dkim:DkimAttributes.Status,mailfrom:MailFromAttributes.MailFromDomainStatus}"
   ```
3. **Send a test** to your new address from another account. It should show up in Gmail as "Their Name via YOUR_BRAND."
4. **Get your SMTP login.**
   ```bash
   terraform output smtp_username
   terraform output -raw smtp_password
   ```
5. **Set up Gmail "Send mail as."** Gmail settings, Accounts and Import, Add another email address.

   | Field | Value |
   | --- | --- |
   | SMTP Server | `email-smtp.YOUR_REGION.amazonaws.com` |
   | Port | `587`, TLS |
   | Username and password | From the outputs above |

6. **Request SES production access.** SES console, Account dashboard, Request production access. Until then you can only send to verified addresses.

## Never commit these

- `*.tfstate` holds your SMTP password in plain text
- `*.tfplan` can hold it too
- `terraform.tfvars` has your real domain and Gmail

The `.gitignore` already covers them. Run `git status` before your first push anyway.

**Never paste the SMTP password anywhere, including READMEs, commit messages, or screenshots.**

## Know before you build

- Sending takes two extra steps: connect Gmail, then get out of the SES sandbox.
- Gmail is your mailbox. No IMAP or webmail.
- You can't use it for "Sign in with Google."
- Every email shows "via YOUR_BRAND."
- Don't hit "Report spam" on forwarded mail. It counts against your own domain.
- Rotate the SMTP key every 90 days.
- Tighten DMARC to `p=quarantine` once your reports look clean.

## Cost

About $0.50 a month on free tier, mostly the Route 53 hosted zone. About $0.60 to $0.75 past free tier. If your domain is already in Route 53, this only adds pennies.

# Part 2: Secure it

**New to any of this?** Part 2 uses S3, KMS, IAM, CodePipeline, and CodeBuild. If any of those are new to you, [AWS Skill Builder](https://skillbuilder.aws) has free training on all of them.

## What Part 2 adds

| Piece | Folder | What it does |
| --- | --- | --- |
| KMS key | `bootstrap` | Encrypts your Terraform state and the pipeline's files |
| S3 bucket | `bootstrap` | Holds your Terraform state. Versioning is optional. |
| CodePipeline | `pipeline` | Plans on every push, waits for your approval, then applies |
| CodeBuild | `pipeline` | Runs `terraform plan` and `terraform apply` for the pipeline |
| SES receipt rules | `pipeline` | Moved here from the root folder so the pipeline never needs a wildcard |

## Where everything lives

```
aws-domain-email/            ← the root folder. Part 1 lives here.
├── main.tf                  ← in the root folder. You edit this one in Step 5.
├── versions.tf              ← in the root folder. You uncomment the backend line in Step 3.
├── backend.hcl              ← in the root folder. You create this in Step 2.
├── bootstrap/               ← a folder inside the root folder. Step 1.
│   └── main.tf              ← in the bootstrap folder. You don't edit this one.
├── pipeline/                ← a folder inside the root folder. Step 7.
│   └── main.tf              ← in the pipeline folder. You don't edit this one.
└── buildspec/               ← a folder inside the root folder. You don't edit these.
```

All of this comes with the repo. The only files you create are `backend.hcl` and your own `terraform.tfvars` files.

**Which terminal?** The commands here work as written on Mac, Linux, and WSL. Windows PowerShell works too, but put quotes around any `-backend-config=...` flag. If you're in Command Prompt, use `copy` instead of `cp`.

## Step 1: Build the state bucket

**Folder: `bootstrap`.**

The repo only has `terraform.tfvars.example`, so create your own `terraform.tfvars` by copying it:

```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars
```

Open the new `bootstrap/terraform.tfvars` and set your region. It has to match the region you used in Part 1. Then, still in `bootstrap`:

```bash
terraform init
terraform plan
terraform apply
```

The plan should say **7 to add, 0 to change, 0 to destroy**.

### Optional: versioning

Every time you run `terraform apply`, your state file gets overwritten. Versioning makes S3 keep the old copies. If your state ever gets corrupted or you delete something by mistake, you can grab an older copy from the S3 console.

The catch is that every old copy still has your SMTP password in it. So there's a second block that deletes old copies after 90 days.

**Cost:** less than a penny a month. The state file is only a few KB, and S3 charges by the GB.

**To turn it on:** uncomment both optional blocks in `bootstrap/main.tf` before you apply. Then the plan says **9 to add** instead of 7.

### Get your values

Still in `bootstrap`:

```bash
terraform output -raw backend_hcl
```

It prints your bucket, region, and KMS key. You need them in the next step.

Keep the state file in the `bootstrap` folder. It has no secrets, but you need it if you ever change the bucket.

## Step 2: Create backend.hcl

**Folder: the root folder.**

The repo only has `backend.hcl.example`. Create your own by making a copy of it in the root folder and naming it `backend.hcl`. Open it and paste in your values from the output.

## Step 3: Turn on the S3 backend

**Folder: the root folder.**

Open `versions.tf` in the root folder and uncomment this line:

```hcl
backend "s3" {}
```

## Step 4: Move your state to S3

**Folder: the root folder.**

```bash
terraform init -migrate-state -backend-config=backend.hcl
```

On PowerShell:

```powershell
terraform init -migrate-state "-backend-config=backend.hcl"
```

Type `yes` when it asks to copy your state to S3. Then run `terraform plan`. It should say **No changes**. If it wants to add or destroy anything, stop and check that `backend.hcl` is right.

Once the plan is clean, delete `terraform.tfstate` and `terraform.tfstate.backup` from the root folder. They still have your SMTP password in them, and S3 has the real copy now.

## Step 5: Hand off the receipt rules

**Folder: the root folder.** Not `bootstrap`, not `pipeline`.

The SES receipt rule actions only accept `"*"` in IAM, so the pipeline doesn't manage them. They move to the `pipeline` folder, which you run by hand.

Open `main.tf` in the root folder and find the Receipt rules section. Comment out the three resources, then uncomment the three `removed` blocks under them. Then, still in the root folder:

```bash
terraform plan
terraform apply
```

The plan should say the three receipt rule resources will no longer be managed by Terraform, with nothing to destroy. If it says destroy, stop.

## Step 6: Put the repo on your GitHub

**Folder: the root folder.**

The pipeline pulls from GitHub, so it needs your own copy. Fork this repo, then point your copy at your fork:

```bash
git remote set-url origin https://github.com/YOUR_USERNAME/aws-domain-email.git
```

Commit your changes to `versions.tf` and `main.tf`. Don't push yet. The pipeline isn't built yet.

## Step 7: Build the pipeline

**Folder: `pipeline`.**

The repo only has `terraform.tfvars.example` here too, so create your own `terraform.tfvars` by copying it:

```bash
cd pipeline
cp terraform.tfvars.example terraform.tfvars
```

Open the new `pipeline/terraform.tfvars` and fill it in. The first five values match your root folder's `terraform.tfvars`. Then add:

| Value | What to put |
| --- | --- |
| `github_repo` | Your fork, like `yourname/aws-domain-email` |
| `approval_email` | Where the approve email goes |
| `terraform_version` | Run `terraform version` and use that number |

The pipeline has to run the same Terraform version you do, or newer. Older Terraform can't read state that a newer one wrote.

This folder keeps its state in the same S3 bucket, under its own key. Still in `pipeline`:

```bash
terraform init -backend-config=../backend.hcl -backend-config=key=aws-domain-email/pipeline.tfstate
terraform plan
terraform apply
```

On PowerShell:

```powershell
terraform init "-backend-config=../backend.hcl" "-backend-config=key=aws-domain-email/pipeline.tfstate"
```

The plan should say **3 to import, 18 to add, 0 to change, 0 to destroy**. The 3 imports are your receipt rules moving in.

## Step 8: Approve GitHub and the email

**In the AWS console.**

1. Open CodePipeline, then Settings, then Connections.
2. Click your connection, then Update pending connection, and sign in to GitHub.
3. Check your email for a message from AWS Notifications and confirm the subscription.

## Step 9: Push

**Folder: the root folder.** Go back up out of `pipeline` first.

```bash
cd ..
git push
```

Open CodePipeline in the console. You'll see Source, Plan, Approve, and Apply.

When it gets to Approve, open the Plan stage logs. It should say **No changes**, since you already applied everything by hand. Approve it from the email or the console.

The pipeline also runs once when it's created. That first run fails because the GitHub connection wasn't approved yet. That's fine. Your push starts a new one.

From now on, every push to `main` goes through the pipeline.

## Never commit these either

- `backend.hcl` has your account ID and KMS key
- `bootstrap/terraform.tfvars` and `pipeline/terraform.tfvars` have your values

The `.gitignore` already covers them. Run `git status` before every push anyway.

## Cost

Part 2 adds about $1 a month for the KMS key. That brings the total to about $1.50 on free tier. The pipeline costs a few cents each time it runs, since CodeBuild and CodePipeline charge by the minute.