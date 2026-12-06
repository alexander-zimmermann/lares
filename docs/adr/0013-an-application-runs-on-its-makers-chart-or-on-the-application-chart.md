# An application runs on its maker's chart, or on the `application` chart

An application runs on its maker's Helm chart when all three hold:

1. **The maker publishes or recommends it.** The chart comes from the
   project behind the software, or that project's documentation names it
   as the way to install on Kubernetes. A chart by a third party does not
   count, however well it is kept.
2. **It is built for the way we run the software.** Its own description
   names our use. Patches on what it renders are fine then. A chart whose
   core has to be switched off to reach our use is built for another one.
3. **It is actively maintained.** The maker has released it within the
   last six months.

Everything else runs on the generic `application` chart: our own services,
software without a maker's chart, and software whose maker's chart fails
the second or third condition. Where a maker's chart exists and is not
used, one comment line above `helmCharts` in the application's
`kustomization.yaml` names the condition it fails.

The rule is applied when an application is added, and again when its chart
stands in the way of a change. Before an application goes on the
`application` chart, the search for a maker's chart is done and its result
is in the pull request.

This decides between charts. It does not decide what stays a plain
manifest beside a chart or without one.

Today the rule keeps these on the `application` chart although a chart
exists:

| Application | Chart | Condition it fails |
| --- | --- | --- |
| `lares-policy-gateway` | `opa-kube-mgmt`, by the OPA project | 2: built for admission control with the `kube-mgmt` sidecar |
| `gatus` | `twin/gatus`, by Gatus's author | 3: no release within six months |
| `hermes` | `hermes-agent`, by one person | 1: not the maker's |
| `node-red` | `node-red`, by SchwarzIT | 1: not the maker's |
| `smtprelay` | `smtprelay`, by one person | 1: not the maker's |

Three reasons carry this:

- **A maker's chart carries what the maker knows.** Its defaults, its
  upgrade steps and its custom resources follow the software, and Renovate
  brings them with the chart's version.
- **A chart held against its purpose is more to explain than a generic
  one.** With its core switched off it contributes a Deployment and a
  Service, which the `application` chart renders in the shape every other
  application here has.
- **A chart nobody releases follows nothing.** The image tag is overridden
  by hand, and its open defects stay ours to patch around.

## Considered options

- **Always the maker's chart, whatever it was built for**: one sentence to
  remember, but the policy gateway would run a chart with its sidecar, its
  webhook, its certificates and its own API rule switched off, and two
  patches on what is left.
- **The maker's chart only when it needs no patch**: every chart here is
  patched for its resources, and the line would move with each chart
  release.
- **Any maintained chart, a third party's included**: more applications
  would leave the generic chart, but each would hang on one person's time
  and on that person's idea of how the software is configured.
- **The `application` chart for everything**: one shape for all, but we
  would rebuild what the makers of the operators, the ingress controller
  and the identity provider maintain.
