{{/* The namespace everything is installed into. Fixed, so the operator can be scoped to it. */}}
{{- define "tiac.namespace" -}}
twingate-in-a-cluster
{{- end }}

{{/* Domain every published app is aliased under. The Gateway's wildcard covers it. */}}
{{- define "tiac.domain" -}}
cluster.internal
{{- end }}

{{/* The Gateway every Web App points at, named by fullnameOverride in values.yaml. */}}
{{- define "tiac.gatewayName" -}}
{{- .Values.operator.gateway.fullnameOverride }}
{{- end }}

{{/* The TwingateResource the Gateway subchart creates for the cluster's API server. */}}
{{- define "tiac.kubernetesResourceName" -}}
{{- printf "%s-resource" (include "tiac.gatewayName" .) }}
{{- end }}

{{/* The operator names the TwingateResource it builds from an annotated Service <service>-resource. */}}
{{- define "tiac.serviceResourceName" -}}
{{- printf "%s-resource" . }}
{{- end }}

{{- define "tiac.network" -}}
{{- required "Set operator.twingateOperator.network to your Twingate network name." .Values.operator.twingateOperator.network }}
{{- end }}

{{- define "tiac.labels" -}}
app.kubernetes.io/part-of: twingate-in-a-cluster
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end }}

{{/* Labels for one app's objects. Call with (dict "ctx" $ "app" "echo"). */}}
{{- define "tiac.appLabels" -}}
{{ include "tiac.labels" .ctx }}
{{ include "tiac.appSelector" . }}
{{- end }}

{{- define "tiac.appSelector" -}}
app.kubernetes.io/name: {{ .app }}
{{- end }}

{{/*
Annotations that publish a Service as a Twingate Web App behind the chart's Gateway.
Call with (dict "ctx" $ "name" "echo" "headers" (dict ...)).
*/}}
{{- define "tiac.webAppAnnotations" -}}
{{- $ctx := .ctx -}}
resource.twingate.com: "true"
resource.twingate.com/type: WebApp
resource.twingate.com/name: {{ printf "Twingate in a Cluster %s" (title .name) | quote }}
resource.twingate.com/alias: {{ printf "%s.%s" .name (include "tiac.domain" $ctx) | quote }}
resource.twingate.com/gatewayName: {{ include "tiac.gatewayName" $ctx | quote }}
resource.twingate.com/gatewayNamespace: {{ include "tiac.namespace" $ctx | quote }}
{{- if $ctx.Values.tls }}
resource.twingate.com/downstreamPort: "443"
resource.twingate.com/downstreamTLSMode: TLS13
{{- else }}
resource.twingate.com/downstreamPort: "80"
resource.twingate.com/downstreamTLSMode: NONE
{{- end }}
{{- with .headers }}
resource.twingate.com/requestHeaderRewrites: {{ toJson . | quote }}
{{- end }}
{{- end }}

{{/* The URL a user opens for a Web App. */}}
{{- define "tiac.webAppURL" -}}
{{- printf "%s://%s.%s" (ternary "https" "http" .ctx.Values.tls) .name (include "tiac.domain" .ctx) }}
{{- end }}

{{/* Restricted pod security, shared by everything the chart runs itself. */}}
{{- define "tiac.podSecurityContext" -}}
runAsNonRoot: true
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{- define "tiac.containerSecurityContext" -}}
allowPrivilegeEscalation: false
capabilities:
  drop: ["ALL"]
{{- end }}
