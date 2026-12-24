# Support

## Where to ask

Open an issue at [github.com/grippado/flux/issues](https://github.com/grippado/flux/issues).
English and Portuguese are both fine.

Support is provided by the author, an individual, on a best-effort basis. There is
no guaranteed response time.

## What to include

- the harness and its version
- the Flux version
- the command you ran and the profile banner it printed
- what you expected and what happened

Issues are public. Remove tokens, private repository names, hostnames, local paths
and any code you cannot share.

## Security reports

There is no private reporting channel at the moment. Open an issue that says only
that you have a security report, with no details, and ask for a private channel.

## Common problems

| symptom | what to check |
|---|---|
| a command aborts naming a missing requirement | install or authenticate the tool it names, then run it again |
| `FLUX_CMD` unavailable | your harness cannot dispatch one Flux command from another; run the verbs one at a time |
| nothing is saved to notes | no vault is configured in your `flux-context.json` |
