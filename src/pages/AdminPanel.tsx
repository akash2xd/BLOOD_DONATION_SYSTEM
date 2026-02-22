import React, { useState, useEffect } from 'react';
import { Navigate } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import ChatbotKnowledgeManager from '../components/ChatbotKnowledgeManager';

const AdminPanel: React.FC = () => {
  const [loading, setLoading] = useState(true);
  const [isAdmin, setIsAdmin] = useState(false);
  const [activeTab, setActiveTab] = useState('chatbot');

  useEffect(() => {
    checkAdminStatus();
  }, []);

  const checkAdminStatus = async () => {
    try {
      setLoading(true);
      
      // Get current user
      const { data: { user }, error: userError } = await supabase.auth.getUser();
      
      if (userError || !user) {
        throw new Error('Not authenticated');
      }
      
      // Check if user has admin role
      // This is a simplified example. In a real app, you'd check against a user_roles table
      // or implement a more sophisticated role-based system
      const { data: profileData, error: profileError } = await supabase
        .from('user_profiles')
        .select('is_admin')
        .eq('id', user.id)
        .single();
      
      if (profileError) {
        console.error('Error checking admin status:', profileError);
        setIsAdmin(false);
        return;
      }
      
      setIsAdmin(profileData?.is_admin || false);
    } catch (error) {
      console.error('Error checking admin status:', error);
      setIsAdmin(false);
    } finally {
      setLoading(false);
    }
  };
  
  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center">
        <div className="flex flex-col items-center">
          <div className="animate-spin w-12 h-12 border-4 border-red-500 border-t-transparent rounded-full"></div>
          <p className="mt-4 text-gray-600">Loading admin panel...</p>
        </div>
      </div>
    );
  }
  
  if (!isAdmin) {
    return <Navigate to="/dashboard" replace />;
  }
  
  const tabs = [
    { id: 'chatbot', label: 'Chatbot Knowledge Base' },
    // Add more tabs as needed for other admin features
    { id: 'users', label: 'User Management' },
    { id: 'settings', label: 'System Settings' },
  ];

  return (
    <div className="min-h-screen bg-gray-50">
      <div className="container mx-auto px-4 py-8">
        <h1 className="text-3xl font-bold text-red-600 mb-6">Admin Panel</h1>
        
        {/* Tab navigation */}
        <div className="flex border-b border-gray-200 mb-6 overflow-x-auto">
          {tabs.map((tab) => (
            <button
              key={tab.id}
              className={`py-3 px-6 font-medium text-sm ${
                activeTab === tab.id
                  ? 'border-b-2 border-red-500 text-red-600'
                  : 'text-gray-500 hover:text-gray-700'
              }`}
              onClick={() => setActiveTab(tab.id)}
            >
              {tab.label}
            </button>
          ))}
        </div>
        
        {/* Tab content */}
        <div className="bg-white rounded-lg shadow-sm p-6">
          {activeTab === 'chatbot' && (
            <ChatbotKnowledgeManager isAdmin={isAdmin} />
          )}
          
          {activeTab === 'users' && (
            <div className="text-center py-10">
              <p className="text-gray-600">User management functionality coming soon.</p>
            </div>
          )}
          
          {activeTab === 'settings' && (
            <div className="text-center py-10">
              <p className="text-gray-600">System settings functionality coming soon.</p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

export default AdminPanel; 