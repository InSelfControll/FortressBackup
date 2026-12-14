import * as API from '../client/api/resources';
import { requireData } from '../client/api/client';
import { useQueryClient } from '@tanstack/react-query';
import toast from 'react-hot-toast';
import { QueryStatus } from './QueryStatus';
import {operationLabel} from './ManagedRestore';
import { ManagedClientOverview } from './ManagedClients';
import React, { useState } from 'react';
import { BackupJob, JobStatus, View } from '../types';
import { Activity, Archive, ArrowRight, CheckCircle2, CircleAlert, HardDrive, LoaderCircle, Play, Server, Stethoscope } from 'lucide-react';
import { queryKeys, useJobs, useSystems, useManagedAgents, useManagedActivity } from '../client/api/queries';

interface DashboardProps {
  searchQuery?: string;
  onNavigate?: (view: View, query?: string, status?: JobStatus) => void;
  onClearSearch?: () => void;
}

const colors = {
  [JobStatus.SUCCESS]: '#42d7ae', [JobStatus.RUNNING]: '#8f98ff', [JobStatus.FAILED]: '#fb8292',
  [JobStatus.WARNING]: '#fbbf24', [JobStatus.REVIEW_REQUIRED]: '#fb923c',
  [JobStatus.IDLE]: '#94a3b8', [JobStatus.CANCELED]: '#c4b5fd',
};
const statusLabel = (status: JobStatus) => status === JobStatus.REVIEW_REQUIRED ? 'Needs review' : status;
const runTime = (job: BackupJob) => Date.parse(job.operationAt || job.lastRun || '') || 0;
const runDate = new Intl.DateTimeFormat(undefined, {month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit'});

function sizeInBytes(job: BackupJob) {
  const match = /^(\d+(?:\.\d+)?)\s*([KMGT]?)(i?)B$/i.exec(job.size?.trim() || '');
  if (!match) return 0;
  const power = ['', 'K', 'M', 'G', 'T'].indexOf(match[2].toUpperCase());
  return Number(match[1]) * (match[3] ? 1024 : 1000) ** power;
}

export const Dashboard: React.FC<DashboardProps> = ({searchQuery = '', onNavigate, onClearSearch}) => {
  const jobsQuery = useJobs();
  const systemsQuery = useSystems();
  const managedAgentsQuery = useManagedAgents();
  const activityQuery = useManagedActivity();
  const windowsRunning = (activityQuery.data || []).reduce((sum, row) => sum + Number(row.count), 0);
  const {data: jobs = []} = jobsQuery;
  const {data: systems = []} = systemsQuery;
  const client = useQueryClient();
  const [busy, setBusy] = useState<'jobs' | 'health' | null>(null);
  const runActions = async (kind: 'jobs' | 'health') => {
    if (busy) return;
    setBusy(kind);
    let completed = 0;
    const errors: string[] = [];
    const ids = kind === 'jobs' ? jobs.filter(job=>job.status === JobStatus.IDLE).map(job=>job.id) : systems.map(system=>system.id);
    try {
      for (const id of ids) {
        try {
          if (kind === 'jobs') requireData(await API.runJob(id));
          else requireData(await API.checkSystem(id));
          completed++;
        } catch (error) {
          errors.push(error instanceof Error ? error.message : 'Operation failed');
        }
      }
      if (errors.length) toast.error(`${completed} succeeded, ${errors.length} failed: ${errors[0]}`);
      else toast.success(`${completed} ${kind === 'jobs' ? 'jobs completed' : 'SSH connections verified'}`);
    } finally {
      await client.invalidateQueries({queryKey: kind === 'jobs' ? queryKeys.jobs : queryKeys.systems});
      setBusy(null);
    }
  };
  const activeJobs = jobs.filter(j => j.status === JobStatus.RUNNING).length;
  const failedJobs = jobs.filter(j => j.status === JobStatus.FAILED).length;
  const successfulJobs = jobs.filter(j => j.status === JobStatus.SUCCESS).length;
  const idle = jobs.filter(job => job.status === JobStatus.IDLE).length;
  const online = systems.filter(system => system.status === 'online').length;
  const offline = systems.filter(system => system.status === 'offline').length;
  const health = systems.length ? Math.round(systems.reduce((sum, system) => sum + system.health, 0) / systems.length) : null;
  const completed = successfulJobs + failedJobs;
  const running = activeJobs + windowsRunning;
  const stats = [
    {
      label: 'Backup jobs', value: jobsQuery.data ? jobs.length : '—', hint: jobsQuery.data && `${idle} idle SSH jobs`,
      icon: Archive, tone: 'text-indigo-300 bg-indigo-400/10',
    },
    {
      label: 'In progress', value: jobsQuery.data && activityQuery.data ? running : '—', hint: 'SSH + Windows',
      icon: Activity, tone: 'text-sky-300 bg-sky-400/10',
    },
    {
      label: 'Systems online', value: systemsQuery.data ? `${online}/${systems.length}` : '—',
      icon: Server, tone: 'text-teal-300 bg-teal-400/10',
      hint: offline && onNavigate
        ? <><button className="inline-flex items-center gap-1 after:absolute after:inset-0 text-amber-300 hover:underline"
            onClick={() => onNavigate('systems')}>{offline} offline <ArrowRight size={13}/></button><span className="hidden xl:inline"> · {health}% avg. health</span></>
        : health !== null && `${health}% avg. health`,
    },
    {
      label: 'Failed jobs', value: jobsQuery.data ? failedJobs : '—',
      icon: CircleAlert, tone: failedJobs ? 'text-rose-300 bg-rose-400/10' : 'text-slate-400 bg-slate-400/10',
      hint: jobsQuery.data && (failedJobs && onNavigate
        ? <button className="inline-flex items-center gap-1 after:absolute after:inset-0 text-rose-300 hover:underline"
            onClick={() => onNavigate('jobs', '', JobStatus.FAILED)}>Review failures <ArrowRight size={13} className="hidden min-[360px]:block"/></button>
        : 'SSH jobs'),
    },
  ];
  const breakdown = Object.values(JobStatus).map(status => ({
    status, count: jobs.filter(job => job.status === status).length,
  })).filter(row => row.count);
  const search = searchQuery.trim().toLowerCase();
  const matches = jobs.filter(job => job.name.toLowerCase().includes(search)).sort((a,b) => runTime(b) - runTime(a));
  const largest = jobs.filter(job => job.lastRun && job.size)
    .map(job => ({job, bytes: sizeInBytes(job)}))
    .filter(row => row.bytes > 0).sort((a, b) => b.bytes - a.bytes).slice(0, 4);

  return (
    <div className="space-y-5 animate-fade-in">
      <QueryStatus pending={jobsQuery.isPending} error={jobsQuery.error} retry={() => void jobsQuery.refetch()} />
      <QueryStatus pending={systemsQuery.isPending} error={systemsQuery.error} retry={() => void systemsQuery.refetch()} />
      <QueryStatus pending={activityQuery.isPending} error={activityQuery.error} retry={() => void activityQuery.refetch()} />
      {!search && <>
        <div className="flex flex-wrap items-center justify-between gap-4">
          <div>
            <h2 className="text-2xl font-semibold tracking-tight">Backup overview</h2>
            <p className="mt-1 text-sm text-slate-400">Monitor SSH jobs and Windows clients.</p>
          </div>
          <div className="flex flex-wrap gap-2">
            <button title="Verify saved SSH connections" className="btn-secondary" onClick={() => runActions('health')} disabled={!!busy || !systems.length || systemsQuery.isError}>
              {busy === 'health' ? <LoaderCircle className="animate-spin" size={17}/> : <Stethoscope size={17}/>}
              {busy === 'health' ? 'Checking…' : 'Check Health'}
            </button>
            <button title={`Run all ${idle} idle SSH jobs`} className="btn-primary" onClick={() => runActions('jobs')} disabled={!!busy || !idle || jobsQuery.isError}>
              {busy === 'jobs' ? <LoaderCircle className="animate-spin" size={16}/> : <Play size={16} fill="currentColor"/>}
              {busy === 'jobs' ? 'Running…' : 'Run Idle Jobs'}
            </button>
          </div>
        </div>
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3 sm:gap-4">
          {stats.map(({label, value, hint, icon: Icon, tone}) => (
            <div className="card relative" key={label}>
              <div className="flex items-center justify-between gap-1">
                <h3 className="text-xs sm:text-sm font-medium text-slate-300">{label}</h3>
                <span className={`hidden min-[460px]:grid md:hidden xl:grid place-items-center rounded-lg w-8 h-8 ${tone}`}><Icon size={18}/></span>
              </div>
              <p className="mt-2 text-3xl font-semibold tracking-tight tabular-nums">{value}</p>
              <p className="text-xs text-slate-400 mt-1">{hint}</p>
            </div>
          ))}
        </div>
        {running > 0 && <section aria-label="Running operations" className="flex flex-wrap items-center gap-x-6 gap-y-2 rounded-xl bg-indigo-400/10 border border-indigo-400/20 px-4 py-3 text-sm">
          <h2 className="flex items-center gap-2 font-semibold text-indigo-200"><Activity size={17}/> Running now</h2>
          {jobs.filter(job => job.status === JobStatus.RUNNING).map(job => <p className="break-words min-w-0" key={job.id}>{job.name} · {job.operation === 'restore' ? 'Restore' : 'Backup'} · {job.tool}</p>)}
          {activityQuery.data?.map(row => <p key={row.operation}>Windows · Restic · {operationLabel(row.operation)} · {row.count} running</p>)}
        </section>}
      </>}

      {jobsQuery.data && (jobs.length > 0 || search ? (
        <div className={search ? '' : 'grid xl:grid-cols-[1.8fr_1fr] gap-5'}>
          <section className="card" aria-label="Recent jobs">
            <div className="flex items-center justify-between flex-wrap gap-2 mb-3">
              <h2 className="font-semibold" aria-live="polite">{search ? `${matches.length} matching job${matches.length === 1 ? '' : 's'}` : 'Recent jobs'}</h2>
              {search ? <button onClick={onClearSearch} className="text-sm text-indigo-300 hover:underline">Back to overview</button>
               : onNavigate && <button className="flex gap-1.5 items-center text-sm text-indigo-300 hover:underline" onClick={() => onNavigate('jobs')}>View all jobs <ArrowRight size={15}/></button>}
            </div>
            {!matches.length && <p className="py-8 text-center text-sm text-slate-400">No jobs match your search. Try a different job name.</p>}
            <div className="divide-y divide-slate-700/60">
              {matches.slice(0, search ? matches.length : 5).map(job => (
                <button key={job.id} disabled={!onNavigate} onClick={() => onNavigate?.('jobs', job.name)}
                  className="w-full py-3 flex items-center gap-3 text-left hover:bg-slate-800/70 group">
                  <span className="hidden sm:grid place-items-center w-9 h-9 rounded-lg text-slate-400 bg-slate-800 group-hover:text-indigo-300">
                    {job.operation === 'restore' ? <HardDrive size={17}/> : <Archive size={17}/>}
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium" title={job.name}>{job.name}</span>
                    <span className="block mt-1 text-xs text-slate-400">{job.tool} · {job.operation === 'restore' ? 'Restore' : 'Backup'}</span>
                    <span className="block sm:hidden text-xs text-slate-400">{runTime(job) ? runDate.format(runTime(job)) : 'Never run'}{job.size && ` · ${job.size}`}</span>
                  </span>
                  <span className="hidden sm:block text-right text-xs text-slate-400">
                    {runTime(job) ? runDate.format(runTime(job)) : 'Never run'}
                    <span className="block mt-1">{job.size || '—'}</span>
                  </span>
                  <span className="sm:w-28 text-right">
                    <span className="inline-flex items-center text-xs rounded-full font-medium gap-1.5 px-2.5 py-1" style={{color:colors[job.status],backgroundColor:colors[job.status]+'16'}}>
                      <span className="w-1.5 h-1.5 rounded-full bg-current"/>{statusLabel(job.status)}
                    </span>
                  </span>
                </button>
              ))}
            </div>
          </section>
          {!search && <section className="card" aria-label="Job status">
            <h2 className="font-semibold">Job status</h2>
            <div className="relative mx-auto w-[184px] my-3" aria-hidden>
              <svg viewBox="0 0 184 184" className="-rotate-90" fill="none">
                {breakdown.map(({status, count}, index) => {
                  const start = breakdown.slice(0, index).reduce((sum, row) => sum + row.count, 0);
                  const gap = breakdown.length === 1 ? 0 : Math.min(jobs.length / 120, count / 5);
                  return <circle key={status} cx="92" cy="92" r="78" strokeWidth="18" stroke={colors[status]}
                    pathLength={jobs.length} strokeDasharray={`${count - gap} ${jobs.length}`} strokeDashoffset={-start}/>;
                })}
              </svg>
              <div className="absolute inset-0 flex flex-col items-center justify-center">
                <span className="text-3xl font-semibold">{jobs.length}</span><span className="text-xs text-slate-400">SSH jobs</span>
              </div>
            </div>
            <dl className="grid grid-cols-2 gap-x-4 gap-y-2 text-sm">
              {breakdown.map(({status, count}) => <div key={status} className="flex items-center gap-2">
                <dt className="flex items-center gap-2 text-slate-300"><span className="w-2 h-2 rounded-full shrink-0" style={{backgroundColor:colors[status]}}/>{statusLabel(status)}</dt>
                <dd className="ml-auto font-medium">{count}</dd>
              </div>)}
            </dl>
            {!!completed && <p className="flex items-center gap-2 mt-5 pt-4 border-t border-slate-700/70 text-sm text-slate-300">
              <CheckCircle2 size={17} className="text-teal-300 shrink-0"/>{Math.round(100*successfulJobs/completed)}% success rate · {successfulJobs} passed, {failedJobs} failed
            </p>}
          </section>}
        </div>
      ) : <section className="card">
        <h2 className="font-semibold">Set up your first SSH backup</h2>
        <p className="text-sm text-slate-400 mt-1">Choose a source system and storage location, then create a backup job.</p>
        {onNavigate && <div className="flex flex-wrap gap-3 mt-4">
          <button className="btn-secondary" onClick={() => onNavigate('systems')}><Server size={16}/> Systems</button>
          <button className="btn-secondary" onClick={() => onNavigate('locations')}><HardDrive size={16}/> Storage Locations</button>
          <button className="btn-primary" onClick={() => onNavigate('jobs')}>Backup Jobs <ArrowRight size={16}/></button>
        </div>}
      </section>)}

      {!search && <>
        <QueryStatus pending={managedAgentsQuery.isPending} error={managedAgentsQuery.error} retry={() => void managedAgentsQuery.refetch()}/>
        <div className={largest.length && managedAgentsQuery.data ? 'grid xl:grid-cols-[1.8fr_1fr] gap-5 items-start' : ''}>
          {managedAgentsQuery.data && <ManagedClientOverview agents={managedAgentsQuery.data} onOpen={onNavigate && (() => onNavigate('managed-clients'))}/>}
          {!!largest.length && <section className="card">
            <h2 className="font-semibold">Largest backups</h2>
            <p className="text-xs text-slate-400 mt-1">Latest reported size per job</p>
            {largest.map(({job, bytes}) => <div className="mt-4" key={job.id}>
              <div className="flex justify-between gap-2 text-sm"><span className="truncate">{job.name}</span><span className="text-slate-300 shrink-0">{job.size}</span></div>
              <div className="h-1.5 mt-2 rounded-full bg-slate-700">
                <div className="h-full rounded-full bg-gradient-to-r from-indigo-500 to-indigo-300" style={{width:`${100 * bytes / largest[0].bytes}%`}}/>
              </div>
            </div>)}
          </section>}
        </div>
      </>}
    </div>
  );
};
