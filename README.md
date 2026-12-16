# tf-app-cicd

React (Vite) app, deployed to a `dev` environment on private S3 + CloudFront
with Terraform and GitHub Actions. State lives in `tf-generic-state-bucket`
(`us-east-2`) under `tf-app-cicd/`.

| Event | What runs |
|---|---|
| Pull request to `main` | test, build, `terraform plan` |
| Push to `main` | test, build, `terraform apply`, upload to S3, invalidate CloudFront |

## Local development

    cd app
    npm install
    npm run dev

## One-time setup

1. Create the GitHub repository (no push yet):

       git init -b main
       gh repo create tf-react-cicd --public

2. Get your OIDC subject prefix. Repositories created after 15 July 2026 include
   numeric IDs:

       gh api repos/gaiyadev/tf-react-cicd --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"'

3. Create the OIDC provider and CI roles with your own AWS credentials:

       cd terraform/bootstrap
       terraform init
       terraform apply

4. Save the role ARNs as repository variables:

       gh variable set AWS_PLAN_ROLE_ARN --body "<plan ARN>"
       gh variable set AWS_DEPLOY_ROLE_ARN --body "<deploy ARN>"

5. In GitHub: Settings > Environments > New environment `dev`, and limit
   deployment branches to `main`. The deploy role trusts this environment.
  

6. Commit and push:

       git add .
       git commit -m "React app with Terraform CI/CD"
       git remote add origin https://github.com/gaiyadev/tf-react-cicd.git
       git push -u origin main

The site URL appears on the `deploy` job.

## Tear down

    cd terraform/app && terraform init && terraform destroy
    cd ../bootstrap && terraform destroy

## Notes

- Enable versioning on the state bucket so a damaged state can be restored:
  `aws s3api put-bucket-versioning --bucket tf-generic-state-bucket --versioning-configuration Status=Enabled`
- Old hashed assets stay in the site bucket so open browser tabs keep working.
