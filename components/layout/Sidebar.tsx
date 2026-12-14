import React from 'react';
import { View, User } from '../../types';
import { Archive, LayoutDashboard, Server, HardDrive, Settings, LogOut, ShieldCheck, Monitor } from 'lucide-react';

interface SidebarProps {
    currentView: View;
    setCurrentView: (view: View) => void;
    currentUser: User | null;
    onLogout: () => void;
    className?: string;
}

const navigation = [
    { id: 'dashboard', label: 'Dashboard', icon: LayoutDashboard, group: 'Overview' },
    { id: 'jobs', label: 'Backup Jobs', icon: Archive },
    { id: 'systems', label: 'Systems', icon: Server, group: 'Infrastructure' },
    { id: 'managed-clients', label: 'Managed Clients', icon: Monitor },
    { id: 'locations', label: 'Storage Locations', icon: HardDrive },
    { id: 'settings', label: 'Settings', icon: Settings, group: 'Administration' },
] as const;

export const Sidebar: React.FC<SidebarProps> = ({ currentView, setCurrentView, currentUser, onLogout, className = '' }) => {
    if (!currentUser) return null;
    const initials = currentUser.name.trim().split(/\s+/).slice(0, 2).map(part => part[0]).join('').toUpperCase();

    return (
        <aside className={`w-60 h-full shrink-0 flex flex-col border-r border-slate-800 bg-[#0e1524] ${className}`}>
            <div className="flex items-center gap-3 px-5 h-[76px] shrink-0">
                <div className="brand-mark"><ShieldCheck size={24} /></div>
                <div>
                    <span className="block text-xl font-bold leading-6 tracking-tight">Fortress</span>
                    <span className="block text-xs text-slate-400">Backup Manager</span>
                </div>
            </div>
            <nav aria-label="Main navigation" className="flex-1 min-h-0 overflow-y-auto px-3 pb-4">
                {navigation.map(item => {
                    if (item.id !== 'dashboard' && currentUser.role !== 'admin') return null;
                    const active = currentView === item.id;
                    return <React.Fragment key={item.id}>
                        {'group' in item && <p className="px-3 mt-7 mb-2 text-[11px] font-semibold uppercase tracking-[.13em] text-slate-400">{item.group}</p>}
                        <button onClick={() => setCurrentView(item.id)} aria-current={active ? 'page' : undefined}
                            className={`flex items-center gap-3 w-full my-1 px-3 h-11 rounded-lg text-sm text-left font-medium transition-colors ${active ? 'bg-indigo-500/20 text-indigo-200 ring-1 ring-inset ring-indigo-400/20' : 'text-slate-300 hover:bg-slate-800 hover:text-white'}`}>
                            <item.icon size={18} className={active ? 'text-indigo-300' : 'text-slate-400'} />
                            {item.label}
                        </button>
                    </React.Fragment>;
                })}
            </nav>
            <div className="flex items-center gap-3 shrink-0 px-4 py-4 border-t border-slate-800">
                <span aria-hidden className="grid place-items-center rounded-full h-9 w-9 bg-indigo-400/20 text-sm text-indigo-200 font-semibold">{initials}</span>
                <div className="min-w-0 flex-1">
                    <p className="text-sm font-medium truncate" title={currentUser.name}>{currentUser.name}</p>
                    <p className="text-xs text-slate-400 capitalize">{currentUser.role}</p>
                </div>
                <button onClick={onLogout} aria-label="Sign Out" title="Sign Out" className="p-3 -mr-2 rounded-lg text-slate-400 hover:bg-slate-800 hover:text-white"><LogOut size={18} /></button>
            </div>
        </aside>
    );
};
