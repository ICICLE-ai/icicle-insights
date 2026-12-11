import type { components } from './schema';

/**
 * Names for the API's own schemas. `schema.d.ts` is generated from `/openapi.json` by
 * `pnpm api:types` — never edit it by hand, regenerate it after a server change.
 */
type Schemas = components['schemas'];

export type Account = Schemas['AccountPublic'];
export type Resource = Schemas['ResourcePublic'];
export type ResourceLink = Schemas['ResourceResourceLink'];
export type ResourceCard = Schemas['PatraCardPublic'];
export type Release = Schemas['ReleasePublic'];
export type Metric = Schemas['MetricPublic'];
export type MetricType = Schemas['MetricType'];
export type Vault = Schemas['VaultPublic'];
export type Admin = Schemas['AdminPublic'];
export type ServiceToken = Schemas['ServiceTokenPublic'];
export type ServiceTokenMinted = Schemas['ServiceTokenMinted'];
export type QueueInsight = Schemas['QueueInsight'];
export type JobFailureInsight = Schemas['JobFailureInsight'];
export type WatermarkInsight = Schemas['WatermarkInsight'];

export type Platform = Schemas['Platform'];
export type ResourceType = Schemas['ResourceType'];
export type VisitSeries = Schemas['VisitSeries'];
export type VisitServiceSeries = Schemas['VisitServiceSeries'];
export type VisitCounts = Schemas['VisitCounts'];
export type PortalService = Schemas['PortalServicePublic'];
export type LoginSettings = Schemas['LoginSettings'];
export type PortalServiceActivity = Schemas['PortalServiceActivity'];
export type AdminAuditEvent = Schemas['AdminAuditEventPublic'];
export type Organization = Schemas['OrganizationPublic'];
export type OrganizationType = Organization['type'];
export type OrganizationWrite = Schemas['OrganizationWrite'];
export type UnclassifiedDomain = Schemas['UnclassifiedDomain'];
export type VisitOrganizationBreakdown = Schemas['VisitOrganizationBreakdown'];
export type VisitOrganizationCount = Schemas['VisitOrganizationCount'];
export type VisitKindCount = Schemas['VisitKindCount'];
export type LoginSeries = Schemas['LoginSeries'];
export type LoginGroup = Schemas['LoginGroup'];
export type LoginGrouping = Schemas['LoginGrouping'];
export type LoginSourceKind = Schemas['LoginSourceKind'];
