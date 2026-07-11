{{/* Common name + label helpers */}}
{{- define "zc.name" -}}
{{- default .Chart.Name .Values.nameOverride -}}
{{- end -}}

{{- define "zc.fullname" -}}
{{- printf "%s-%s" .Release.Name (include "zc.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "zc.labels" -}}
app.kubernetes.io/name: {{ include "zc.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}
