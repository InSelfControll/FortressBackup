import React, { useState } from 'react';
import {
    Brain, Database, Shield, Lock, Settings as SettingsIcon
} from 'lucide-react';
import { AIConfig, DatabaseConfig, SSOConfig } from '../types';
import { AIConfigTab } from './settings/AIConfigTab';
import { DatabaseConfigTab } from './settings/DatabaseConfigTab';
import { SSOConfigTab } from './settings/SSOConfigTab';
import { SecurityTab } from './settings/SecurityTab';
import { DataManagementTab } from './settings/DataManagementTab';

interface SettingsProps {
    authMode?: 'local' | 'sso';
    onUpdateAuthMode?: (mode: 'local' | 'sso') => void | Promise<void>;
    aiConfig: AIConfig;
    dbConfig: DatabaseConfig | null;
    ssoConfig: SSOConfig | null;
    onUpdateAIConfig: (config: AIConfig) => void | Promise<void>;
    onUpdateDBConfig: (config: DatabaseConfig) => void | Promise<void>;
    onUpdateSSOConfig: (config: SSOConfig) => void | Promise<void>;
    onResetApp: () => void | Promise<void>;
    onExportData: () => void | Promise<void>;
    onImportData: (data: string) => void | Promise<void>;
}

type SettingsTab = 'ai' | 'database' | 'sso' | 'security' | 'data';

export const Settings: React.FC<SettingsProps> = ({
    aiConfig,
    authMode,
    onUpdateAuthMode,
    dbConfig,
    ssoConfig,
    onUpdateAIConfig,
    onUpdateDBConfig,
    onUpdateSSOConfig,
    onResetApp,
    onExportData,
    onImportData
}) => {
    const [activeTab, setActiveTab] = useState<SettingsTab>('ai');

    const tabs = [
        { id: 'ai', label: 'AI Configuration', icon: Brain },
        { id: 'database', label: 'Database', icon: Database },
        { id: 'sso', label: 'SSO / Identity', icon: Shield },
        { id: 'security', label: 'Security', icon: Lock },
        { id: 'data', label: 'Data Management', icon: SettingsIcon },
    ];

    return (
        <div className="space-y-8 animate-fade-in">
            <div className="flex justify-between items-center">
                <div>
                    <h2 className="text-2xl font-semibold tracking-tight">System configuration</h2>
                    <p className="text-sm text-slate-400 mt-1">Manage sign-in, security, data, and integrations.</p>
                </div>
            </div>

            {/* Tabs */}
            <div role="group" aria-label="Settings sections" className="flex flex-wrap gap-1.5">
                {tabs.map((tab) => {
                    const Icon = tab.icon;
                    const isActive = activeTab === tab.id;
                    return (
                        <button
                            key={tab.id} aria-pressed={isActive}
                            onClick={() => setActiveTab(tab.id as SettingsTab)}
                            className={`flex items-center gap-2 px-3 py-2.5 rounded-lg transition-colors ${isActive
                                ? 'bg-indigo-500/20 text-indigo-200 ring-1 ring-inset ring-indigo-400/20'
                                : 'text-slate-300 hover:bg-slate-800'
                                }`}
                        >
                            <Icon size={18} />
                            <span className="text-sm font-medium">{tab.label}</span>
                        </button>
                    );
                })}
            </div>

            {/* Tab Content */}
            <div className="card">
                {activeTab === 'ai' && (
                    <AIConfigTab config={aiConfig} onUpdate={onUpdateAIConfig} />
                )}

                {activeTab === 'database' && (
                    <DatabaseConfigTab config={dbConfig} onUpdate={onUpdateDBConfig} />
                )}

                {activeTab === 'sso' && (
                    <SSOConfigTab config={ssoConfig} onUpdate={onUpdateSSOConfig} authMode={authMode} onUpdateAuthMode={onUpdateAuthMode} />
                )}

                {activeTab === 'security' && (
                    <SecurityTab />
                )}

                {activeTab === 'data' && (
                    <DataManagementTab
                        onExport={onExportData}
                        onImport={onImportData}
                        onReset={onResetApp}
                    />
                )}
            </div>
        </div>
    );
};
