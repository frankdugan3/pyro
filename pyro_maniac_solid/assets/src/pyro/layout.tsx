// The adapters of the layout group: each takes the contract props of
// `../components` and renders the generated Pyro component. They only map
// callbacks and data (the names are the contract's); the behavior is in
// the Pyro components. An optional callback is passed only when it is set:
// the Pyro components show the feature when it is handled (`handled?/1`).

import { children, For } from 'solid-js';
import {
  Attachment as PyroAttachment,
  AttachmentList as PyroAttachmentList,
  FormGrid as PyroFormGrid,
  FormItem as PyroFormItem,
  PageFrame as PyroPageFrame,
  PageHeader as PyroPageHeader,
  Pagination as PyroPagination,
  Row as PyroRow,
  Section as PyroSection,
  Step as PyroStep,
  Steps as PyroSteps,
  Tab as PyroTab,
  Tabs as PyroTabs,
  Toolbar as PyroToolbar,
  Value as PyroValue,
} from '@pyro/solid';
import type {
  AttachmentListProps,
  FormGridProps,
  FormItemProps,
  PageFrameProps,
  PageHeaderProps,
  PaginationProps,
  PyroComponents,
  RowProps,
  SectionProps,
  StepProps,
  StepsProps,
  TabProps,
  TabsProps,
  ToolbarProps,
  ValueProps,
} from '../components';

/** `undefined` for no content, so the Pyro component sees an empty slot. */
const content = (node: unknown) => (node == null || node === false || node === '' ? undefined : node);

function PageHeader(props: PageHeaderProps) {
  return (
    <PyroPageHeader
      title={props.title}
      level={props.level ?? 1}
      backHref={props.back?.href}
      backLabel={props.back?.label}
      description={content(props.description)}
      meta={content(props.meta)}
      actions={content(props.actions)}
    />
  );
}

function PageFrame(props: PageFrameProps) {
  return <PyroPageFrame width={props.width ?? 'full'}>{props.children}</PyroPageFrame>;
}

function Row(props: RowProps) {
  return <PyroRow>{props.children}</PyroRow>;
}

function Toolbar(props: ToolbarProps) {
  return <PyroToolbar label={props.label}>{props.children}</PyroToolbar>;
}

function Value(props: ValueProps) {
  // An empty value (null, '', false) shows the dash of the Pyro component.
  const resolved = children(() => props.children);
  const empty = () => resolved.toArray().every((node) => node == null || node === '' || (node as unknown) === false);
  return (
    <PyroValue
      label={props.label}
      width={props.size}
      hideLabel={props.hideLabel ?? false}
      masked={props.masked ?? false}
      onReveal={props.onReveal ? () => props.onReveal?.() : undefined}
      description={content(props.description)}
    >
      {empty() ? undefined : resolved()}
    </PyroValue>
  );
}

function FormGrid(props: FormGridProps) {
  return (
    <PyroFormGrid columns={props.maxColumns ?? undefined}>
      {props.children}
    </PyroFormGrid>
  );
}

function FormItem(props: FormItemProps) {
  return <PyroFormItem size={props.size}>{props.children}</PyroFormItem>;
}

function Section(props: SectionProps) {
  return (
    <PyroSection
      title={props.title}
      level={props.level ?? 2}
      collapsible={props.collapsible ?? false}
      open={props.open}
      description={content(props.description)}
      actions={content(props.actions)}
      onToggle={props.onToggle ? (detail: { open: boolean }) => props.onToggle?.(detail.open) : undefined}
    >
      {props.children}
    </PyroSection>
  );
}

function Tabs(props: TabsProps) {
  return (
    <PyroTabs
      label={props.label}
      selected={props.selected}
      orientation={props.orientation ?? 'horizontal'}
      onSelect={(detail: { id: string }) => props.onSelect(detail.id)}
      panel={content(props.panel)}
    >
      {props.children}
    </PyroTabs>
  );
}

/** `id` is the value of the Pyro tab. */
function Tab(props: TabProps) {
  return (
    <PyroTab value={props.id} count={props.count ?? undefined} errors={props.errors} href={props.href}>
      {props.children}
    </PyroTab>
  );
}

function Steps(props: StepsProps) {
  return (
    <PyroSteps
      label={props.label}
      orientation={props.orientation ?? 'horizontal'}
      onSelect={props.onSelect ? (detail: { id: string }) => props.onSelect?.(detail.id) : undefined}
    >
      {props.children}
    </PyroSteps>
  );
}

/** `id` is the value of the Pyro step. */
function Step(props: StepProps) {
  return (
    <PyroStep value={props.id} status={props.status} description={props.description || undefined} optional={props.optional ?? false}>
      {props.children}
    </PyroStep>
  );
}

function Pagination(props: PaginationProps) {
  return (
    <PyroPagination
      info={props.info}
      page={props.page}
      pageCount={props.pageCount ?? undefined}
      hasPrevious={props.hasPrevious}
      hasNext={props.hasNext}
      pageSize={props.pageSize}
      pageSizes={props.pageSizes}
      loadMore={props.loadMore ?? false}
      onPrevious={() => props.onPrevious()}
      onNext={() => props.onNext()}
      onPage={props.onPage ? (detail: { page: number }) => props.onPage?.(detail.page) : undefined}
      onPageSize={(detail: { size: number }) => props.onPageSize(detail.size)}
    />
  );
}

/** The files become `Attachment` children; `empty` comes from their number. */
function AttachmentList(props: AttachmentListProps) {
  return (
    <PyroAttachmentList
      label={props.label}
      empty={props.emptyText || undefined}
      onRemove={props.onRemove ? (detail: { id: string }) => props.onRemove?.(detail.id) : undefined}
    >
      <For each={props.files}>
        {(file) => (
          <PyroAttachment
            value={file.id}
            name={file.name}
            size={file.size ?? undefined}
            contentType={file.contentType ?? undefined}
            url={file.url ?? undefined}
          />
        )}
      </For>
    </PyroAttachmentList>
  );
}

export const layoutComponents = {
  PageHeader,
  PageFrame,
  Row,
  Toolbar,
  Value,
  FormGrid,
  FormItem,
  Section,
  Tabs,
  Tab,
  Steps,
  Step,
  Pagination,
  AttachmentList,
} satisfies Partial<PyroComponents>;
