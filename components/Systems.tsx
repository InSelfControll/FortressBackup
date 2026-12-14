import { checkSystem } from '../client/api/resources';
import { requireData } from '../client/api/client';
import { QueryStatus } from './QueryStatus';
import React, { useState } from 'react';
import { System } from '../types';
import { useSystems, useJobs, useSSHKeys } from '../client/api/queries';
import { useDeleteSystem } from '../client/api/mutations';
import { toast } from 'react-hot-toast';
import { Server, Plus, Key } from 'lucide-react';
import { SystemCard } from './systems/SystemCard';
import { DeploymentTerminal } from './systems/DeploymentTerminal';
import { AddSystemModal } from './systems/AddSystemModal';
import { EditSystemModal } from './systems/EditSystemModal';
import { SSHKeyManager } from './systems/SSHKeyManager';

interface SystemsProps { searchQuery?: string }

export const Systems: React.FC<SystemsProps> = ({ searchQuery = '' }) => {
  const systemsQuery = useSystems();
  const { data: systems = [] } = systemsQuery;
  const sshKeysQuery = useSSHKeys();
  const { data: sshKeys = [] } = sshKeysQuery;
  const deleteSystemMutation = useDeleteSystem();

  const [isModalOpen, setIsModalOpen] = useState(false);
  const [isEditModalOpen, setIsEditModalOpen] = useState(false);
  const [editingSystem, setEditingSystem] = useState<System | null>(null);
  const [isKeyManagerOpen, setIsKeyManagerOpen] = useState(false);
  const [deployingSystem, setDeployingSystem] = useState<System | null>(null);
  const [checking, setChecking] = useState<string | null>(null);
  const checkConnection = async (system: System) => {
    if (checking) return;
    setChecking(system.id);
    try { toast.success(requireData(await checkSystem(system.id)).message); }
    catch(error) { toast.error(error instanceof Error ? error.message : 'Connection check failed'); }
    finally { setChecking(null); void systemsQuery.refetch(); }
  };

  const handleDeploy = (system: System) => {
    setDeployingSystem(system);
  };

  const finalizeDeployment = () => {
    void systemsQuery.refetch();
    toast.success('System updated with installed tools');
  };

  const handleEditSystem = (system: System) => {
    setEditingSystem(system);
    setIsEditModalOpen(true);
  };

  const handleDeleteSystem = (id: string) => {
    deleteSystemMutation.mutate(id, {
      onSuccess: () => toast.success('System deleted')
    });
  };

  const handleEditModalClose = () => {
    setIsEditModalOpen(false);
    setEditingSystem(null);
  };

  const matches = systems.filter(system => `${system.name} ${system.host}`.toLowerCase().includes(searchQuery.trim().toLowerCase()));
  return (
    <div className="space-y-8">
      <QueryStatus pending={systemsQuery.isPending} error={systemsQuery.error} retry={() => void systemsQuery.refetch()} />
      <QueryStatus pending={sshKeysQuery.isPending} error={sshKeysQuery.error} retry={() => void sshKeysQuery.refetch()} />
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h2 className="text-2xl font-semibold tracking-tight">SSH systems</h2>
          <p className="mt-1 text-sm text-slate-400">Check connections and manage SSH keys for backup sources.</p>
        </div>
        <div className="flex flex-wrap gap-3">
          <button onClick={() => setIsKeyManagerOpen(true)} className="btn-secondary">
            <Key size={18} /> Identity Vault ({sshKeys.length})
          </button>
          <button onClick={() => setIsModalOpen(true)} className="btn-primary">
            <Plus size={18} /> Register Node
          </button>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4 sm:gap-6">
        {!systemsQuery.isPending && !systemsQuery.error && systems.length === 0 && (
          <div className="col-span-full py-16 text-center border-2 border-dashed border-slate-800 rounded-[2rem] bg-slate-800/20">
            <Server size={48} className="mx-auto text-slate-700 mb-4" />
            <h3 className="text-lg font-bold text-slate-400">No Systems Registered</h3>
            <p className="text-slate-400 text-sm mt-2">Register a system to back up files over SSH.</p>
          </div>
        )}
        {!!systems.length && !matches.length && (
          <p role="status" className="card text-sm text-slate-300 col-span-full">No systems match your search. Try another name or clear the search.</p>
        )}
        {matches.map((system) => (
          <SystemCard
            key={system.id}
            system={system}
            onEdit={handleEditSystem}
            onDelete={handleDeleteSystem}
            onDeploy={handleDeploy}
            onCheck={system => void checkConnection(system)}
            isChecking={checking === system.id}
          />
        ))}
      </div>

      {deployingSystem && (
        <DeploymentTerminal
          system={deployingSystem}
          sshKeys={sshKeys}
          onClose={() => setDeployingSystem(null)}
          onComplete={finalizeDeployment}
        />
      )}

      <AddSystemModal
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        sshKeys={sshKeys}
      />

      {editingSystem && (
        <EditSystemModal
          isOpen={isEditModalOpen}
          onClose={handleEditModalClose}
          system={editingSystem}
          sshKeys={sshKeys}
        />
      )}

      <SSHKeyManager
        isOpen={isKeyManagerOpen}
        onClose={() => setIsKeyManagerOpen(false)}
        sshKeys={sshKeys}
      />
    </div>
  );
};
