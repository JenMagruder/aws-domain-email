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

## What Part 2 adds

| Piece | What it does |
| --- | --- |
| KMS key | Encrypts your Terraform state |
| S3 bucket | Holds your Terraform state. Versioning is optional. |

These live in the `bootstrap` folder. You run it once, by hand.

## Step 1: Bootstrap the state bucket

```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars
# set region to the same one you used in Part 1

terraform init
terraform plan
terraform apply
```

The plan should say **7 to add, 0 to change, 0 to destroy**.

### Optional: versioning

Every time you run `terraform apply`, your state file gets overwritten. Versioning makes S3 keep the old copies instead of throwing them away. If your state ever gets corrupted or you delete something by mistake, you can restore an older copy from the S3 console.

The tradeoff is that every old copy still has your SMTP password in it. That's why the second optional block deletes old copies after 90 days.

**Cost:** less than a penny a month. A state file for this project is only a few KB, and S3 charges by the GB. Even with a new copy every time you apply, you'd never notice it on your bill.

**To turn it on:** uncomment both optional blocks in `bootstrap/main.tf` before you apply. The first one turns on versioning. The second one cleans up old copies. Then the plan says **9 to add** instead of 7.

### Get your values

```bash
terraform output -raw backend_hcl
```

Keep the state file in the `bootstrap` folder. It has no secrets, but you need it if you ever change the bucket.

## Step 2: Make backend.hcl

In the main folder, make a copy of `backend.hcl.example` and name it `backend.hcl`. Open it and replace the bucket, region, and KMS key with the values from the output above.

## Step 3: Turn on the S3 backend

In the main folder, open `versions.tf` and uncomment this line:

```hcl
backend "s3" {}
```

## Step 4: Move your state to S3

From the main folder:

```bash
terraform init -migrate-state -backend-config=backend.hcl
```

On Windows PowerShell, put quotes around the whole flag, or PowerShell splits it at the dot:

```powershell
terraform init -migrate-state "-backend-config=backend.hcl"
```

Type `yes` when it asks to copy your state to S3. Then run `terraform plan`. It should say **No changes**. If it wants to add or destroy anything, stop and check that `backend.hcl` is right.

Once the plan is clean, delete `terraform.tfstate` and `terraform.tfstate.backup` from the main folder. They still have your SMTP password in them, and S3 has the real copy now.

## Never commit this either

- `backend.hcl` has your account ID and KMS key

The `.gitignore` already covers it.

## Cost

Part 2 adds about $1 a month for the KMS key. That brings the total to about $1.50 on free tier.