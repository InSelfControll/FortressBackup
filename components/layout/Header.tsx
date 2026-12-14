import React from 'react';
import { View } from '../../types';
import { Menu, Search, Settings, X } from 'lucide-react';

interface HeaderProps {
    currentView: View;
    setCurrentView: (view: View) => void;
    searchQuery: string;
    setSearchQuery: (query: string) => void;
    onOpenNavigation?: () => void;
    navigationOpen?: boolean;
    showSettings?: boolean;
    showSearch?: boolean;
}

export const Header: React.FC<HeaderProps> = ({ currentView, setCurrentView, searchQuery, setSearchQuery, onOpenNavigation, navigationOpen = false, showSettings = true, showSearch = true }) => {

    const titles = {dashboard: 'Dashboard', jobs: 'Backup Jobs', systems: 'Systems', 'managed-clients': 'Managed Clients', locations: 'Storage Locations', settings: 'Settings', setup: 'Setup'};
    const placeholder = currentView === 'systems' ? 'Search by name or host...' : currentView === 'locations' ? 'Search by name or path...' : 'Search jobs...';
    const input = React.useRef<HTMLInputElement>(null);

    return (
        <header className="shrink-0 border-b border-slate-800 px-4 sm:px-6 bg-[#0e1524]">
            <div className="max-w-7xl mx-auto flex flex-wrap items-center gap-x-3 py-2 sm:py-4 gap-y-2">
                <button onClick={onOpenNavigation} aria-label="Open navigation menu" aria-expanded={navigationOpen} aria-controls="mobile-navigation"
                    className="lg:hidden p-3 -ml-3 rounded-lg text-slate-300 hover:bg-slate-800"><Menu size={20} /></button>
                <h1 className="text-lg font-semibold tracking-tight mr-auto">{titles[currentView]}</h1>
                {showSearch && <div className="relative order-last w-full sm:order-none sm:w-72">
                    <Search className="absolute left-3 top-1/2 -translate-y-1/2 text-slate-400 pointer-events-none" size={17} />
                    <input ref={input} type="text" placeholder={placeholder} aria-label="Search" value={searchQuery}
                        onChange={event => setSearchQuery(event.target.value)}
                        onKeyDown={event => { if (event.key === 'Escape') setSearchQuery(''); }}
                        className="w-full pl-10 pr-11 h-11 rounded-lg text-sm bg-slate-800/60 border border-slate-700 placeholder:text-slate-400" />
                    {searchQuery && <button aria-label="Clear search" className="absolute right-0 top-0 p-3 text-slate-300 rounded-lg hover:bg-slate-700"
                        onClick={() => { setSearchQuery(''); input.current?.focus(); }}><X size={20} /></button>}
                </div>}
                {showSettings && currentView !== 'settings' && <button onClick={() => setCurrentView('settings')} aria-label="Settings" title="Settings"
                    className="p-3 rounded-lg text-slate-300 hover:bg-slate-800"><Settings size={20} /></button>}
            </div>
        </header>
    );
};
