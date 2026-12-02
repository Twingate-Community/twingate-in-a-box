{{- define "tiac.namespace" -}}
twingate-in-a-cluster
{{- end }}

{{- define "tiac.domain" -}}
cluster.internal
{{- end }}

{{- define "tiac.gatewayName" -}}
{{- .Values.operator.gateway.fullnameOverride }}
{{- end }}

{{- define "tiac.kubernetesResourceName" -}}
{{- printf "%s-resource" (include "tiac.gatewayName" .) }}
{{- end }}

{{/* The operator names a Service's Resource <service>-resource. */}}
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

{{/* Publishes a Service as a Web App. Call with (dict "ctx" $ "name" "echo" "headers" (dict ...)). */}}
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

{{- define "tiac.webAppURL" -}}
{{- printf "%s://%s.%s" (ternary "https" "http" .ctx.Values.tls) .name (include "tiac.domain" .ctx) }}
{{- end }}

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
