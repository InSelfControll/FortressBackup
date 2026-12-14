import { QueryStatus } from './QueryStatus';
import React, { useState, useMemo } from 'react';
import { BackupJob, JobStatus, BackupTool, AIConfig } from '../types';
import { Archive, Plus, Filter } from 'lucide-react';
import { RestoreModal } from './RestoreModal';
import { useJobs, useSystems, useLocations } from '../client/api/queries';
import { useDeleteJob, useRunJob } from '../client/api/mutations';
import { toast } from 'react-hot-toast';
import { JobCard } from './jobs/JobCard';
import { JobModal } from './jobs/JobModal';
import { JobLogs } from './jobs/JobLogs';

interface JobsProps {
  aiConfig: AIConfig;
  searchQuery?: string;
  initialStatus?: JobStatus;
}

export const Jobs: React.FC<JobsProps> = ({ aiConfig, searchQuery = '', initialStatus }) => {
  const jobsQuery = useJobs();
  const { data: jobs = [] } = jobsQuery;
  const systemsQuery = useSystems();
  const { data: systems = [] } = systemsQuery;
  const locationsQuery = useLocations();
  const { data: locations = [] } = locationsQuery;

  const deleteJobMutation = useDeleteJob();
  const runJobMutation = useRunJob();

  const [isModalOpen, setIsModalOpen] = useState(false);
  const [editingJob, setEditingJob] = useState<BackupJob | null>(null);
  const [selectedJob, setSelectedJob] = useState<BackupJob | null>(null);

  // Restore State
  const [isRestoreModalOpen, setIsRestoreModalOpen] = useState(false);
  const [restoreJob, setRestoreJob] = useState<BackupJob | null>(null);

  // Filter states
  const [statusFilter, setStatusFilter] = useState<JobStatus | 'all'>(initialStatus ?? 'all');
  const [toolFilter, setToolFilter] = useState<BackupTool | 'all'>('all');
  const [showFilters, setShowFilters] = useState(!!initialStatus);

  const filteredJobs = useMemo(() => {
    return jobs.filter(job => {
      const matchesSearch = job.name.toLowerCase().includes(searchQuery.trim().toLowerCase());
      const matchesStatus = statusFilter === 'all' || job.status === statusFilter;
      const matchesTool = toolFilter === 'all' || job.tool === toolFilter;
      return matchesSearch && matchesStatus && matchesTool;
    });
  }, [jobs, searchQuery, statusFilter, toolFilter]);

  const openCreateModal = () => {
    setEditingJob(null);
    setIsModalOpen(true);
  };

  const openEditModal = (job: BackupJob) => {
    setEditingJob(job);
    setIsModalOpen(true);
  };

  const openRestoreModal = (job: BackupJob) => {
    setRestoreJob(job);
    setIsRestoreModalOpen(true);
  };

  const handleDeleteJob = (id: string) => {
    deleteJobMutation.mutate(id, {
      onSuccess: () => toast.success('Job deleted')
    });
  };

  const handleRunJob = (id: string) => {
    runJobMutation.mutate(id);
  };

  const getSystemName = (id: string) => systems.find(s => s.id === id)?.name || 'Unknown';
  const getLocationName = (id: string) => locations.find(l => l.id === id)?.name || 'Unknown';

  return (
    <div className="space-y-6">
      <QueryStatus pending={jobsQuery.isPending} error={jobsQuery.error} retry={() => void jobsQuery.refetch()} />
      <QueryStatus pending={systemsQuery.isPending} error={systemsQuery.error} retry={() => void systemsQuery.refetch()} />
      <QueryStatus pending={locationsQuery.isPending} error={locationsQuery.error} retry={() => void locationsQuery.refetch()} />
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h2 className="text-2xl font-semibold tracking-tight">Scheduled and manual jobs</h2>
          <p className="mt-1 text-sm text-slate-400">Run backups, review logs, or restore files.</p>
        </div>
        <div className="flex flex-wrap gap-3">
          <button
            aria-expanded={showFilters} onClick={() => setShowFilters(!showFilters)}
            className={`flex items-center gap-2 px-4 py-2 rounded-xl text-sm font-medium transition-all ${showFilters ? 'bg-indigo-600/10 text-indigo-200 border border-indigo-500/20' : 'bg-slate-800 text-slate-400 border border-slate-700 hover:border-slate-600'}`}
          >
            <Filter size={16} /> Filters
            {(statusFilter !== 'all' || toolFilter !== 'all') && <span aria-hidden>({Number(statusFilter !== 'all') + Number(toolFilter !== 'all')})</span>}
          </button>
          <button onClick={openCreateModal} className="btn-primary">
            <Plus size={16} /> Create Job
          </button>
        </div>
      </div>

      {/* Filter Bar */}
      {showFilters && (
        <div className="flex flex-wrap gap-4 p-4 bg-slate-800/40 rounded-2xl border border-slate-700/50 animate-in slide-in-from-top-2 duration-200">
          <select
            aria-label="Job status" value={statusFilter}
            onChange={e => setStatusFilter(e.target.value as any)}
            className="bg-slate-900 border border-slate-700 rounded-xl px-4 py-2 text-sm text-white outline-none"
          >
            <option value="all">All statuses</option>
            {Object.values(JobStatus).map(s => <option key={s} value={s}>{s}</option>)}
          </select>
          <select
            aria-label="Backup tool" value={toolFilter}
            onChange={e => setToolFilter(e.target.value as any)}
            className="bg-slate-900 border border-slate-700 rounded-xl px-4 py-2 text-sm text-white outline-none"
          >
            <option value="all">All Tools</option>
            {Object.values(BackupTool).map(t => <option key={t} value={t}>{t}</option>)}
          </select>
          <button className="text-sm text-indigo-300 hover:underline" onClick={() => {setToolFilter('all'); setStatusFilter('all');}}>Reset filters</button>
        </div>
      )}

      <div className="grid grid-cols-1 gap-4">
        {!jobsQuery.isPending && !jobsQuery.error && filteredJobs.length === 0 && (
          <div className="py-12 text-center border-2 border-dashed border-slate-800 rounded-xl bg-slate-800/20">
            <Archive size={48} className="mx-auto text-slate-700 mb-4" />
            <h3 className="text-lg font-medium text-slate-400">
              {jobs.length === 0 ? 'No backup jobs yet' : 'No jobs match your filters'}
            </h3>
            <p className="text-slate-400 text-sm mt-2">
              {jobs.length === 0 ? 'Create a job to schedule your first backup.' : 'Try adjusting your search or filter criteria.'}
            </p>
          </div>
        )}
        {filteredJobs.map((job) => (
          <JobCard
            key={job.id}
            job={job}
            systemName={getSystemName(job.sourceId)}
            locationName={getLocationName(job.destinationId)}
            onEdit={openEditModal}
            onViewLogs={() => setSelectedJob(job)}
            onRestore={openRestoreModal}
            onRun={handleRunJob}
            onDelete={handleDeleteJob}
            isRunning={job.status === JobStatus.RUNNING}
            isRunPending={runJobMutation.isPending}
          />
        ))}
      </div>

      {restoreJob && (
        <RestoreModal
          job={restoreJob}
          systems={systems}
          isOpen={isRestoreModalOpen}
          onClose={() => { setIsRestoreModalOpen(false); setRestoreJob(null); }}
        />
      )}

      {isModalOpen && (
        <JobModal
          job={editingJob}
          isOpen={isModalOpen}
          onClose={() => setIsModalOpen(false)}
          systems={systems}
          locations={locations}
          aiConfig={aiConfig}
        />
      )}

      {selectedJob && (
        <JobLogs
          job={jobs.find(job => job.id === selectedJob.id) || selectedJob}
          onClose={() => setSelectedJob(null)}
          systemName={getSystemName(selectedJob.sourceId)}
          locationName={getLocationName(selectedJob.destinationId)}
        />
      )}
    </div>
  );
};