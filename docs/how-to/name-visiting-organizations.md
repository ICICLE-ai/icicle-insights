# Name the organizations visits come from

How to turn the email domains in visits into named, typed organizations. For administrators.

Why visits record domains and merge small ones is in
[Service visits](../explanation/service-visits.md).

## 1. See which domains need a name

In the console, open **Organizations**. **Waiting to be named** lists every domain with visits but
no name, most visited first. Until it is named, a domain shows on **Usage** as itself, such as
`ucsd.edu`.

## 2. Name one domain

1. Click **Name it** beside the domain, or **Add organization**.
2. Check the **Domain**. Enter `osu.edu`, not `cse.osu.edu`: subdomains are stored as their parent.
3. Type the **Name** and pick the **Type**.
4. Click **Add organization**.

Past visits from that domain take the name at once.

## 3. Import a researched list

For many domains at once, prepare one line per organization: domain, type, then name. The name
goes last, so it may contain commas.

```
domain,type,name
osu.edu,academia,The Ohio State University
ucsd.edu,academia,University of California, San Diego
ornl.gov,national lab,Oak Ridge National Laboratory
```

Types are academia, national lab, industry, government, nonprofit and other.

1. Click **Import list** and paste the lines into **List**.
2. Fix any line the form names. Then click the import button, which counts the lines it will
   send, such as **Import 3**.

Importing a domain that is already named replaces its name and type. Re-import a corrected list
whenever the research changes.

## Check it worked

The domain leaves **Waiting to be named**. On **Usage**, under **Organizations**, its row shows the
name and type.

Sign-in providers such as `gmail.com` or `github.com` are refused. They name no organization.

#icicle-insights# #How-To# #Administrator#
