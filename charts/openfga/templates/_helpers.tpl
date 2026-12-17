{{/*
Expand the name of the chart.
*/}}
{{- define "openfga.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "openfga.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Expand the namespace of the release.
Allows overriding it for multi-namespace deployments in combined charts.
*/}}
{{- define "openfga.namespace" -}}
{{- default .Release.Namespace .Values.namespaceOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "openfga.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "openfga.labels" -}}
helm.sh/chart: {{ include "openfga.chart" . }}
{{ include "openfga.selectorLabels" . }}
{{- with .Values.commonLabels }}
{{ . | toYaml }}
{{- end }}
app.kubernetes.io/component: authorization-controller
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: openfga
{{- end }}

{{/*
Selector labels
*/}}
{{- define "openfga.selectorLabels" -}}
app.kubernetes.io/name: {{ include "openfga.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "openfga.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "openfga.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Create the name of the migration service account to use (operator mode only)
*/}}
{{- define "openfga.migrationServiceAccountName" -}}
{{- if .Values.migration.serviceAccount.create }}
{{- default (printf "%s-migration" (include "openfga.fullname" .)) .Values.migration.serviceAccount.name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- required "migration.serviceAccount.name must be set when migration.serviceAccount.create=false" .Values.migration.serviceAccount.name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
Identity of the datastore the operator migrates. The operator runs the migration
again whenever this changes, e.g. when the chart points at a different database
with the same OpenFGA image. Credentials in the URI are left out, so a password
change does not count and no secret goes into the hash. migration.trigger is any
user-chosen string that forces another run, for changes the chart cannot see
such as a Secret rotated under the same name.
*/}}
{{- define "openfga.migrationTrigger" -}}
{{- $ds := .Values.datastore -}}
{{- $uri := regexReplaceAll "^([a-z0-9+.-]+://)?[^@/]*@" (toString (default "" $ds.uri)) "${1}" -}}
{{- dict "engine" $ds.engine "uri" $uri "username" $ds.username "uriSecret" $ds.uriSecret "existingSecret" $ds.existingSecret "secretKeys" $ds.secretKeys "trigger" .Values.migration.trigger | toJson | sha256sum | trunc 16 -}}
{{- end -}}

{{/*
migrate.annotations without Helm hook keys, as JSON for the operator to put on
the migration Job and its pod
*/}}
{{- define "openfga.migrationAnnotations" -}}
{{- $out := dict -}}
{{- range $k, $v := .Values.migrate.annotations -}}
{{- if not (or (hasPrefix "helm.sh/" $k) (kindIs "invalid" $v)) -}}{{- $_ := set $out $k (toString $v) -}}{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{/*
Return true if the openfga-operator runs the database migrations for this release
*/}}
{{- define "openfga.operatorMigrations" -}}
{{- if and (index .Values "openfga-operator" "enabled") .Values.datastore.applyMigrations (has .Values.datastore.engine (list "postgres" "mysql")) -}}
true
{{- end -}}
{{- end -}}

{{/*
Return true if a secret object should be created
*/}}
{{- define "openfga.createSecret" -}}
{{- if not (or .Values.global.postgresql.auth.existingSecret .Values.auth.existingSecret) -}}
    {{- true -}}
{{- end -}}
{{- end -}}

{{- define "openfga.datastore.secretName" -}}
{{ include "openfga.fullname" . }}-datastore-secret
{{- end -}}

{{- define "openfga.datastore.secondary.secretName" -}}
{{ include "openfga.fullname" . }}-secondary-datastore-secret
{{- end -}}

{{- define "openfga.datastore.secondary.envConfig" -}}
{{- if .Values.datastore.secondary.engine -}}
- name: OPENFGA_DATASTORE_SECONDARY_ENGINE
  value: "{{ .Values.datastore.secondary.engine }}"
{{- end -}}

{{- if .Values.datastore.secondary.uriSecret }}
- name: OPENFGA_DATASTORE_SECONDARY_URI
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.secondary.uriSecret }}"
      key: uri
{{- else if and (.Values.datastore.secondary.existingSecret) (.Values.datastore.secondary.secretKeys.uriKey) }}
- name: OPENFGA_DATASTORE_SECONDARY_URI
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.secondary.existingSecret }}"
      key: "{{ .Values.datastore.secondary.secretKeys.uriKey }}"
{{- else if .Values.datastore.secondary.uri }}
- name: OPENFGA_DATASTORE_SECONDARY_URI
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secondary.secretName" . | quote }}
      key: "uri"
{{- end -}}

{{- if and (.Values.datastore.secondary.existingSecret) (.Values.datastore.secondary.secretKeys.usernameKey) }}
- name: OPENFGA_DATASTORE_SECONDARY_USERNAME
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.secondary.existingSecret }}"
      key: "{{ .Values.datastore.secondary.secretKeys.usernameKey }}"
{{- else if .Values.datastore.secondary.username }}
- name: OPENFGA_DATASTORE_SECONDARY_USERNAME
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secondary.secretName" . | quote }}
      key: "username"
{{- end -}}

{{- if and (.Values.datastore.secondary.existingSecret) (.Values.datastore.secondary.secretKeys.passwordKey) }}
- name: OPENFGA_DATASTORE_SECONDARY_PASSWORD
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.secondary.existingSecret }}"
      key: "{{ .Values.datastore.secondary.secretKeys.passwordKey }}"
{{- else if .Values.datastore.secondary.password }}
- name: OPENFGA_DATASTORE_SECONDARY_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secondary.secretName" . | quote }}
      key: "password"
{{- end -}}
{{- end -}}

{{- define "openfga.datastore.envConfig" -}}
{{- if .Values.datastore.engine -}}
- name: OPENFGA_DATASTORE_ENGINE
  value: "{{ .Values.datastore.engine }}"
{{- end -}}

{{- if .Values.datastore.uriSecret }}
- name: OPENFGA_DATASTORE_URI
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.uriSecret }}"
      key: uri
{{- else if and (.Values.datastore.existingSecret) (.Values.datastore.secretKeys.uriKey) }}
- name: OPENFGA_DATASTORE_URI
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.existingSecret }}"
      key: "{{ .Values.datastore.secretKeys.uriKey }}"
{{- else if .Values.datastore.uri }}
- name: OPENFGA_DATASTORE_URI
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secretName" . | quote }}
      key: "uri"
{{- end -}}

{{- if and (.Values.datastore.existingSecret) (.Values.datastore.secretKeys.usernameKey) }}
- name: OPENFGA_DATASTORE_USERNAME
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.existingSecret }}"
      key: "{{ .Values.datastore.secretKeys.usernameKey }}"
{{- else if .Values.datastore.username }}
- name: OPENFGA_DATASTORE_USERNAME
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secretName" . | quote }}
      key: "username"
{{- end -}}

{{- if and (.Values.datastore.existingSecret) (.Values.datastore.secretKeys.passwordKey) }}
- name: OPENFGA_DATASTORE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: "{{ .Values.datastore.existingSecret }}"
      key: "{{ .Values.datastore.secretKeys.passwordKey }}"
{{- else if .Values.datastore.password }}
- name: OPENFGA_DATASTORE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "openfga.datastore.secretName" . | quote }}
      key: "password"
{{- end -}}
{{- end -}}

{{/*
Return true if the chart renders the migration hook Job
*/}}
{{- define "openfga.migrate.hookJob" -}}
{{- if and (not (index .Values "openfga-operator" "enabled")) (has .Values.datastore.engine (list "postgres" "mysql")) .Values.datastore.applyMigrations (eq .Values.datastore.migrationType "job") -}}
true
{{- end -}}
{{- end -}}

{{/*
Return true if nothing the migration Job reads is created by this release
*/}}
{{- define "openfga.migrate.externalDatastore" -}}
{{- $ds := .Values.datastore -}}
{{- $uriFromSecret := or $ds.uriSecret (and $ds.existingSecret $ds.secretKeys.uriKey) -}}
{{- $chartUsername := and $ds.username (not (and $ds.existingSecret $ds.secretKeys.usernameKey)) -}}
{{- $chartPassword := and $ds.password (not (and $ds.existingSecret $ds.secretKeys.passwordKey)) -}}
{{- if and $uriFromSecret (not $chartUsername) (not $chartPassword) (not .Values.postgresql.enabled) (not .Values.mysql.enabled) (not .Values.extraObjects) -}}
true
{{- end -}}
{{- end -}}

{{/*
Annotations of the migration hook Job, as JSON
*/}}
{{- define "openfga.migrate.hookAnnotations" -}}
{{- $annotations := dict -}}
{{- if not (kindIs "invalid" .Values.migrate.annotations) -}}
{{- $events := ternary "pre-install,pre-upgrade" "post-install,post-upgrade,post-rollback,post-delete" (eq (include "openfga.migrate.externalDatastore" .) "true") -}}
{{- $annotations = dict "helm.sh/hook" $events "helm.sh/hook-weight" "-5" "helm.sh/hook-delete-policy" "before-hook-creation" -}}
{{- range $k, $v := .Values.migrate.annotations -}}
{{- if kindIs "invalid" $v -}}
{{- $_ := unset $annotations $k -}}
{{- else -}}
{{- $_ := set $annotations $k $v -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- toJson $annotations -}}
{{- end -}}

{{/*
Return true if the migration Job runs as a pre-install hook
*/}}
{{- define "openfga.migrate.preInstallHook" -}}
{{- if include "openfga.migrate.hookJob" . -}}
{{- $events := get (include "openfga.migrate.hookAnnotations" . | fromJson) "helm.sh/hook" | default "" | nospace | splitList "," -}}
{{- if has "pre-install" $events -}}
true
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Name of the service account the migration hook Job runs as
*/}}
{{- define "openfga.migrate.hookServiceAccountName" -}}
{{- if and .Values.serviceAccount.create (include "openfga.migrate.preInstallHook" .) -}}
{{ include "openfga.fullname" . | trunc 55 | trimSuffix "-" }}-migrate
{{- else -}}
{{ include "openfga.serviceAccountName" . }}
{{- end -}}
{{- end -}}

{{/*
Annotations of the migration hook Job's own service account, as JSON
*/}}
{{- define "openfga.migrate.hookServiceAccountAnnotations" -}}
{{- $job := include "openfga.migrate.hookAnnotations" . | fromJson -}}
{{- $annotations := dict -}}
{{- range $k, $v := .Values.serviceAccount.annotations -}}
{{- if not (hasPrefix "helm.sh/" $k) -}}
{{- $_ := set $annotations $k $v -}}
{{- end -}}
{{- end -}}
{{- range $k := list "helm.sh/hook" "helm.sh/hook-delete-policy" -}}
{{- with get $job $k -}}
{{- $_ := set $annotations $k . -}}
{{- end -}}
{{- end -}}
{{- $_ := set $annotations "helm.sh/hook-weight" (sub (int (get $job "helm.sh/hook-weight")) 5 | toString) -}}
{{- toJson $annotations -}}
{{- end -}}
